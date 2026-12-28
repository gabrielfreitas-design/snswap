// The Bluetooth (HID) connection, through the WebHID interface built into Chromium.
(() => {
  class HIDLink {
    static async open() {
      const found = (await navigator.hid.getDevices()).filter((d) => d.vendorId === 0x057e && d.productId === 0x2017);
      if (!found.length) throw new Error("No controller found. Connect it in Bluetooth settings.");
      if (found.length > 1) throw new Error("More than one SNES controller is connected. Leave only one.");
      const link = new HIDLink(found[0]);
      if (!link.device.opened) await link.device.open();
      link.device.addEventListener("inputreport", link.listener);
      // Ask for the simple input format so replies are not buried under button data
      await link.request(0x03, [0x3f]);
      return link;
    }

    constructor(device) {
      this.device = device;
      this.packet = 0;
      this.waiting = null;
      this.listener = (event) => this.waiting?.(event);
    }

    async close() {
      this.device.removeEventListener("inputreport", this.listener);
      await this.device.close();
    }

    async request(sub, args, { match = [], attempts = 5, timeout = 500 } = {}) {
      for (let i = 0; i < attempts; i++) {
        // The report ID (0x01) is passed separately, so this is one byte shorter than on the wire
        const out = new Uint8Array(48);
        out.set([this.packet++ & 0x0f, 0x00, 0x01, 0x40, 0x40, 0x00, 0x01, 0x40, 0x40, sub, ...args]);
        let timer;
        const reply = new Promise((resolve) => {
          timer = setTimeout(() => resolve(null), timeout);
          this.waiting = ({ reportId, data }) => {
            const b = new Uint8Array(data.buffer, data.byteOffset, data.byteLength);
            // 0x21 = subcommand reply; after the ID: byte 12 acknowledgement, 13 subcommand
            if (reportId !== 0x21 || b.length < 15 || !(b[12] & 0x80) || b[13] !== sub) return;
            const payload = [...b.slice(14)];
            if (match.every((v, j) => payload[j] === v)) resolve({ status: b[1], data: payload });
          };
        });
        try {
          await this.device.sendReport(0x01, out);
        } catch {
          clearTimeout(timer);
          throw new Error("Lost the connection to the controller.");
        }
        const answer = await reply;
        clearTimeout(timer);
        this.waiting = null;
        if (answer) return answer;
      }
      throw new Error("The controller did not answer. Is it still connected?");
    }
  }

  window.HIDLink = HIDLink;
})();
