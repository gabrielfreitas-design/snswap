// Controller logic, ported from the Mac app (Core.swift). No hardware or screen code here,
// so it can be tested against a simulated controller. Works in the page and in Node.
(() => {
  const SCHEMES = { us: 0x00, japan: 0x01, europe: 0x02 };
  const NAMES = { 0x00: "North America", 0x01: "Japan", 0x02: "Europe" };
  const MIN_VOLTS = 3.75; // the range is about 3.3 V (empty) to 4.2 V (full)
  const CHUNK = 0x1d, SECTOR = 0x6000, SIZE = 0x1000, USER = 0x8000;
  const SECTOR_READS = Math.ceil(SIZE / CHUNK);
  const TYPE = 0x12, VARIANT = 0x5c, SNES = 0x0b;

  const same = (a, b) => a.length === b.length && a.every((v, i) => v === b[i]);

  /** link.request(sub, args, {match, attempts, timeout}) -> {status, data}
      store.save(name, bytes) must fail rather than replace an existing file. */
  class Pad {
    constructor(link, store, report = () => {}) {
      this.link = link;
      this.store = store;
      this.report = report;
      this.done = 0;
      this.total = 0;
    }

    start(total) {
      this.total = total;
      this.done = 0;
      this.report(0);
    }

    step() {
      if (this.total) this.report(Math.min(1, ++this.done / this.total));
    }

    async read(address, size) {
      const out = [];
      while (out.length < size) {
        const at = address + out.length, n = Math.min(CHUNK, size - out.length);
        const header = [at & 0xff, (at >> 8) & 0xff, (at >> 16) & 0xff, (at >> 24) & 0xff, n];
        const { data } = await this.link.request(0x10, header, { match: header });
        if (data.length < 5 + n) throw new Error("The controller sent a short answer.");
        out.push(...data.slice(5, 5 + n));
        this.step();
      }
      return out;
    }

    async write(address, bytes) {
      const header = [address & 0xff, (address >> 8) & 0xff, 0, 0, bytes.length];
      // Sent once: repeating a write while the controller is still erasing is not safe
      const { data } = await this.link.request(0x11, [...header, ...bytes], { attempts: 1, timeout: 3000 });
      if (data[0] !== 0) throw new Error("The controller refused the write.");
      this.step();
    }

    async power() {
      const { status, data } = await this.link.request(0x50, []);
      if (data.length < 2) throw new Error("Could not read the battery.");
      return { volts: ((data[0] | (data[1] << 8)) * 2.5) / 1000, charging: (status & 0x10) !== 0 };
    }

    async info() {
      if ((await this.read(SECTOR + TYPE, 1))[0] !== SNES) {
        throw new Error("This is not an SNES controller. Nothing was changed.");
      }
      const value = (await this.read(SECTOR + VARIANT, 1))[0];
      return { value, ...(await this.power()) };
    }

    /** Saves the settings and user areas, each read twice. */
    async backup() {
      const stamp = new Date().toISOString().replace(/[-:T.Z]/g, "");
      for (const [name, address] of [["factory", SECTOR], ["user", USER]]) {
        const data = await this.read(address, SIZE);
        if (!same(await this.read(address, SIZE), data)) {
          throw new Error("Two readings differ. Move the controller closer and try again.");
        }
        await this.store.save(`${stamp}-${name}.bin`, data);
      }
    }

    async set(value) {
      const now = await this.info();
      if (now.value === value) return `Your controller is already set to ${NAMES[value]}.`;
      if (!(now.value in NAMES)) throw new Error("The controller holds an unexpected value. Nothing was changed.");
      if (now.volts < MIN_VOLTS) {
        throw new Error(`The battery is too low (${now.volts.toFixed(2)} V). Charge it first. Nothing was changed.`);
      }
      // Backup reads two blocks twice; then one read, the write, and the verifying read
      this.start(6 * SECTOR_READS + 1);
      await this.backup();
      const expected = await this.read(SECTOR, SIZE);
      await this.write(SECTOR + VARIANT, [value]);
      expected[VARIANT] = value;
      if (!same(await this.read(SECTOR, SIZE), expected)) {
        throw new Error("Verification failed. Keep the controller connected and use “Repair from Backup” with the newest factory file.");
      }
      return "Done. Restart your Switch, then pair the controller again.";
    }

    /** Puts the settings area back to what a backup holds, even if it was partly erased. */
    async restore(image) {
      if (image.length !== SIZE || image[TYPE] !== SNES) {
        throw new Error("That file is not a settings backup of an SNES controller.");
      }
      const current = await this.read(SECTOR, SIZE);
      if (current[TYPE] !== SNES && current[TYPE] !== 0xff) throw new Error("The connected device is not an SNES controller.");
      if (!current.slice(0, 16).every((v, i) => v === image[i] || v === 0xff)) {
        throw new Error("That backup is from a different controller.");
      }
      const blocks = [];
      for (let i = 0; i < SIZE; i++) {
        if (current[i] !== image[i] && i >= (blocks.at(-1)?.[1] ?? 0)) blocks.push([i, Math.min(i + CHUNK, SIZE)]);
      }
      if (!blocks.length) return "The controller already matches that backup.";
      const { volts, charging } = await this.power();
      if (volts < MIN_VOLTS && !charging) throw new Error("The battery is too low. Charge it first. Nothing was changed.");
      this.start(5 * SECTOR_READS + blocks.length);
      await this.backup();
      for (const [from, to] of blocks) await this.write(SECTOR + from, image.slice(from, to));
      if (!same(await this.read(SECTOR, SIZE), image)) {
        throw new Error("Verification failed. Keep the controller connected and try again.");
      }
      return "Repaired and verified.";
    }
  }

  const api = { Pad, SCHEMES, NAMES, consts: { CHUNK, SECTOR, TYPE, VARIANT, SNES } };
  if (typeof module !== "undefined") module.exports = api;
  else window.Core = api;
})();
