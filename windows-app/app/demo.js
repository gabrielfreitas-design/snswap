// Developer only: a pretend controller for trying the app with nothing connected.
// The downloadable app is built without this file (see build-consumer.js).
(() => {
  const Core = typeof module !== "undefined" ? require("./core.js") : window.Core;
  const { SCHEMES } = Core;
  const { CHUNK, SECTOR, TYPE, VARIANT, SNES } = Core.consts;
    /** A pretend controller, for trying the app with nothing connected. */
    class DemoLink {
      constructor(delay = 5, type = SNES, value = SCHEMES.europe) {
        this.delay = delay;
        this.millivolts = 4000;
        this.writes = 0;
        this.refuse = false;
        this.flash = new Array(0x10000).fill(0xff);
        this.flash[SECTOR + TYPE] = type;
        this.flash[SECTOR + VARIANT] = value;
        [..."TESTSERIAL000000"].forEach((c, i) => (this.flash[SECTOR + i] = c.charCodeAt(0)));
      }

      async request(sub, args, { attempts = 5 } = {}) {
        if (this.delay) await new Promise((r) => setTimeout(r, this.delay));
        if (sub === 0x50) {
          const raw = Math.round(this.millivolts / 2.5);
          return { status: 0x90, data: [raw & 0xff, raw >> 8] };
        }
        const at = args[0] | (args[1] << 8), n = args[4];
        if (n > CHUNK) throw new Error("request too long");
        if (sub === 0x10) return { status: 0x90, data: [...args.slice(0, 5), ...this.flash.slice(at, at + n)] };
        if (sub !== 0x11 || attempts !== 1) throw new Error("writes must be sent once");
        this.writes++;
        if (this.refuse) return { status: 0x90, data: [1] };
        args.slice(5, 5 + n).forEach((v, i) => (this.flash[at + i] = v));
        return { status: 0x90, data: [0] };
      }
    }

  const api = { DemoLink };
  if (typeof module !== "undefined") module.exports = api;
  else window.DemoLink = DemoLink;
})();
