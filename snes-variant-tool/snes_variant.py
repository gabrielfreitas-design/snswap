#!/usr/bin/env python3
"""Read, back up and change the region variant byte of a Switch Online SNES controller.

    python3 snes_variant.py info          # read only
    python3 snes_variant.py backup        # read only, saves the two settings sectors
    python3 snes_variant.py backup --full # read only, saves all 512 KB (slow)
    python3 snes_variant.py set us        # backs up, asks, writes one byte, verifies
    python3 snes_variant.py set eu        # undo
    python3 snes_variant.py restore backups/<file>.bin   # put saved settings back

Needs `pip install hidapi` and the controller connected to this Mac over Bluetooth.
"""
import argparse
import datetime
import pathlib
import struct
import sys
import time

VENDOR_ID, PRODUCT_ID = 0x057E, 0x2017
DEVICE_TYPE_ADDR, DEVICE_TYPE_SNES = 0x6012, 0x0B
COLOR_ADDR = 0x6050
VARIANT_ADDR = 0x605C
# Measured with a controller and a Switch: 0x00 shows the purple US icon; 0x01 and 0x02
# show coloured buttons (0x02 = Europe, 0x01 = Japan is inferred). Some public tables differ.
VARIANTS = {"us": 0x00, "jp": 0x01, "eu": 0x02}
NEUTRAL_RUMBLE = bytes([0x00, 0x01, 0x40, 0x40] * 2)
MIN_VOLTS = 3.75  # the range is about 3.3 V (empty) to 4.2 V (full)
CHUNK = 0x1D  # largest SPI read the controller accepts
BACKUP_DIR = pathlib.Path(__file__).resolve().parent / "backups"


class Controller:
    def __init__(self, device):
        self.device = device
        self.packet = 0
        self.battery = None  # 8 full, 6 medium, 4 low, 2 critical, 0 empty
        self.charging = False

    def subcommand(self, sub, args=b"", match=b"", attempts=5, timeout=0.5):
        """Send a subcommand and return the reply payload, retrying if it gets lost."""
        for _ in range(attempts):
            report = bytes([0x01, self.packet & 0x0F]) + NEUTRAL_RUMBLE + bytes([sub]) + args
            self.packet += 1
            self.device.write(report.ljust(49, b"\x00"))
            deadline = time.monotonic() + timeout
            while time.monotonic() < deadline:
                reply = bytes(self.device.read(362, 100))
                # 0x21 = subcommand reply; byte 13 is the ACK (high bit set), 14 the subcommand
                if (len(reply) > 15 and reply[0] == 0x21 and reply[13] & 0x80
                        and reply[14] == sub and reply[15:15 + len(match)] == match):
                    self.battery = (reply[2] >> 4) & 0xE  # the lowest bit means "charging"
                    self.charging = bool(reply[2] & 0x10)
                    return reply[15:]
        raise RuntimeError("No reply to subcommand 0x%02X. Is the controller still connected?" % sub)

    def read(self, address, size):
        data = b""
        while len(data) < size:
            n = min(CHUNK, size - len(data))
            request = struct.pack("<IB", address + len(data), n)
            chunk = self.subcommand(0x10, request, match=request)[5:5 + n]
            if len(chunk) != n:
                raise RuntimeError("Short SPI read at 0x%X" % (address + len(data)))
            data += chunk
            if size > 0x1000 and len(data) % (CHUNK * 500) == 0:
                print("  %d%%" % (100 * len(data) // size), flush=True)
        return data

    def write(self, address, data):
        # Sent once: repeating a write while the controller is still erasing is not safe
        status = self.subcommand(0x11, struct.pack("<IB", address, len(data)) + data,
                                 attempts=1, timeout=3.0)[0]
        if status != 0:
            raise RuntimeError("Controller refused the write (status 0x%02X)" % status)

    def write_byte(self, address, value):
        self.write(address, bytes([value]))


def connect():
    try:
        import hid
    except ImportError:
        sys.exit("Missing library. Run: python3 -m pip install hidapi")
    found = hid.enumerate(VENDOR_ID, PRODUCT_ID)
    if not found:
        sys.exit("No Switch Online SNES controller found. Connect it in Bluetooth settings first.")
    if len({d["path"] for d in found}) > 1:
        sys.exit("More than one SNES controller connected. Leave only the one you want to change.")
    device = hid.device()
    device.open_path(found[0]["path"])
    return Controller(device)


def check_is_snes(pad):
    kind = pad.read(DEVICE_TYPE_ADDR, 1)[0]
    if kind != DEVICE_TYPE_SNES:
        sys.exit("Device type is 0x%02X, expected 0x0B (SNES). Nothing was changed." % kind)


def variant_name(value):
    return next((k.upper() for k, v in VARIANTS.items() if v == value), "unknown")


def power(pad):
    """Battery voltage and whether it is charging (subcommand 0x50, read only)."""
    reply = pad.subcommand(0x50)
    return (reply[0] | reply[1] << 8) * 2.5 / 1000, pad.charging


def show_info(pad):
    check_is_snes(pad)
    value = pad.read(VARIANT_ADDR, 1)[0]
    colors = pad.read(COLOR_ADDR, 12)
    print("Device type : 0x0B (SNES)")
    print("Battery     : %.3f V, charging: %s" % (power(pad)[0], "yes" if pad.charging else "no"))
    print("Variant     : 0x%02X (%s)" % (value, variant_name(value)))
    for i, label in enumerate(("Body", "Buttons", "Left grip", "Right grip")):
        print("%-12s: #%s" % (label, colors[i * 3:i * 3 + 3].hex().upper()))


def backup(pad, full=False, check=True):
    """Save flash to disk. Each region is read twice so a bad transfer can't pass as a backup."""
    if check:
        check_is_snes(pad)
    BACKUP_DIR.mkdir(exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    regions = [("full", 0x0, 0x80000)] if full else [("factory", 0x6000, 0x1000),
                                                     ("user", 0x8000, 0x1000)]
    for name, address, size in regions:
        print("Reading %s region twice..." % name, flush=True)
        data = pad.read(address, size)
        if pad.read(address, size) != data:
            sys.exit("The two reads differ. Move the controller closer and try again.")
        path = BACKUP_DIR / ("%s-%s.bin" % (stamp, name))
        with open(path, "xb") as f:
            f.write(data)
        print("Saved", path)


def set_variant(pad, target):
    check_is_snes(pad)
    current = pad.read(VARIANT_ADDR, 1)[0]
    wanted = VARIANTS[target]
    if current == wanted:
        print("Already set to %s. Nothing to do." % target.upper())
        return
    if current not in VARIANTS.values():
        sys.exit("Unexpected current value 0x%02X. Not writing." % current)
    volts, charging = power(pad)
    print("Battery: %.3f V, %s" % (volts, "charging" if charging else "not charging"))
    if volts < MIN_VOLTS:
        sys.exit("Battery is too low. Charge the controller first. Nothing was changed.")
    backup(pad)
    prompt = "Write 0x%02X -> 0x%02X (%s -> %s) at 0x605C? Type 'yes': " % (
        current, wanted, variant_name(current), target.upper())
    if input(prompt).strip() != "yes":
        print("Cancelled. Nothing was changed.")
        return
    before = pad.read(0x6000, 0x1000)
    pad.write_byte(VARIANT_ADDR, wanted)
    after = pad.read(0x6000, 0x1000)
    expected = bytearray(before)
    expected[VARIANT_ADDR - 0x6000] = wanted
    if after != bytes(expected):
        sys.exit("VERIFY FAILED: the factory sector is not what was expected. "
                 "Keep the controller on and keep the files in backups/.")
    print("Done. Variant is now %s and the rest of the sector is unchanged." % target.upper())


def restore(pad, path):
    """Put the factory sector (0x6000-0x6FFF) back to what a backup holds.

    This has to work after a failed write, when the sector may be partly or fully erased
    (0xFF), so an erased device type or serial number is accepted.
    """
    image = pathlib.Path(path).read_bytes()
    if len(image) == 0x80000:
        image = image[0x6000:0x7000]
    if len(image) != 0x1000 or image[DEVICE_TYPE_ADDR - 0x6000] != DEVICE_TYPE_SNES:
        sys.exit("Not a factory or full backup of an SNES controller. Nothing was changed.")
    current = pad.read(0x6000, 0x1000)
    if current[DEVICE_TYPE_ADDR - 0x6000] not in (DEVICE_TYPE_SNES, 0xFF):
        sys.exit("The connected controller is not an SNES controller. Nothing was changed.")
    if any(now not in (saved, 0xFF) for now, saved in zip(current[:16], image[:16])):
        sys.exit("That backup is from a different controller. Nothing was changed.")
    changes = [i for i in range(0x1000) if current[i] != image[i]]
    if not changes:
        print("The controller already matches the backup. Nothing to do.")
        return
    backup(pad, check=False)
    if input("Write %d byte(s) from the backup? Type 'yes': " % len(changes)).strip() != "yes":
        print("Cancelled. Nothing was changed.")
        return
    # Write in blocks, each starting at a byte that differs, to keep the number of writes low
    done = 0
    for i in changes:
        if i >= done:
            done = min(i + CHUNK, 0x1000)
            pad.write(0x6000 + i, image[i:done])
    if pad.read(0x6000, 0x1000) != image:
        sys.exit("VERIFY FAILED: the sector still differs from the backup. Keep the controller on.")
    print("Restored and verified.")


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("info")
    commands.add_parser("backup").add_argument("--full", action="store_true")
    commands.add_parser("set").add_argument("region", choices=sorted(VARIANTS))
    commands.add_parser("restore").add_argument("file")
    args = parser.parse_args()

    pad = connect()
    # Stop the controller streaming input so replies are not buried
    pad.subcommand(0x03, bytes([0x3F]))
    if args.command == "info":
        show_info(pad)
    elif args.command == "backup":
        backup(pad, args.full)
    elif args.command == "restore":
        restore(pad, args.file)
    else:
        set_variant(pad, args.region)


if __name__ == "__main__":
    main()
