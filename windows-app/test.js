// Runs the controller logic against a simulated controller: node test.js
const assert = require("node:assert");
const { Pad, SCHEMES } = require("./app/core.js");
const { DemoLink } = require("./app/demo.js");

const files = new Map();
const store = {
  save(name, bytes) {
    let free = name;
    while (files.has(free)) free = free.replace(".bin", "-2.bin");
    files.set(free, [...bytes]);
  },
};
const link = (type, value) => new DemoLink(0, type, value);

(async () => {
  const good = link();
  const seen = [];
  await new Pad(good, store, (p) => seen.push(p)).set(SCHEMES.us);
  assert(good.flash[0x605c] === 0 && good.writes === 1);
  assert(seen[0] === 0 && seen.at(-1) === 1 && seen.slice(0, -1).every((p) => p < 1), "progress runs 0 to 1");
  assert(seen.every((p, i) => !i || p >= seen[i - 1]));

  const same = link(0x0b, 0);
  await new Pad(same, store).set(SCHEMES.us);
  assert(same.writes === 0);

  for (const [label, pretend] of [["wrong device", link(0x03)], ["unknown value", link(0x0b, 0x7f)]]) {
    await assert.rejects(new Pad(pretend, store).set(SCHEMES.us), label);
    assert(pretend.writes === 0);
  }
  const flat = link();
  flat.millivolts = 3600;
  await assert.rejects(new Pad(flat, store).set(SCHEMES.us), /too low/);
  assert(flat.writes === 0);
  const locked = link();
  locked.refuse = true;
  await assert.rejects(new Pad(locked, store).set(SCHEMES.us), /refused/);
  assert(locked.flash[0x605c] === 2);

  // A failed backup must stop the write
  const unsaved = link();
  const broken = { save() { throw new Error("disk full"); } };
  await assert.rejects(new Pad(unsaved, broken).set(SCHEMES.us), /disk full/);
  assert(unsaved.writes === 0);

  // Wiped settings area: restore must still work
  const wiped = link();
  for (let i = 0x6100; i < 0x6150; i++) wiped.flash[i] = i & 0xff;
  const original = [...wiped.flash];
  files.clear();
  await new Pad(wiped, store).backup();
  const saved = [...files.entries()].find(([n]) => n.endsWith("factory.bin"))[1];
  wiped.flash.fill(0xff, 0x6000, 0x7000);
  await new Pad(wiped, store).restore(saved);
  assert.deepStrictEqual(wiped.flash, original);

  const other = link();
  other.flash[0x6000] = 0x41;
  await assert.rejects(new Pad(other, store).restore(saved), /different controller/);
  assert(other.writes === 0);

  console.log("ALL WINDOWS APP TESTS PASSED");
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
