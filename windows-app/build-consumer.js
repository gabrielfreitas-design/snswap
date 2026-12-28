// Builds the app people download: a copy of the project with demo mode removed, packaged for Windows.
// Run: node build-consumer.js. Output: ../consumer/SNSwap-win32-x64 and ../app-downloads/SNSwap-windows-beta.zip
const fs = require("node:fs");
const path = require("node:path");
const { execFileSync } = require("node:child_process");

const root = __dirname;
const stage = path.join(root, "build", "consumer");
const out = path.resolve(root, "..", "consumer");
const downloads = path.resolve(root, "..", "app-downloads");

// Exact text changes. Each must match once, so a change to the source cannot silently leave demo code in.
const changes = {
  "main.js": [
    ['const demo = process.argv.includes("--demo");\n', ""],
    [', additionalArguments: demo ? ["--demo"] : []', ""],
  ],
  "preload.js": [['  demo: process.argv.includes("--demo"),\n', ""]],
  "package.json": [['    "demo": "electron . --demo",\n', ""]],
  "app/index.html": [
    ['<script src="demo.js"></script>\n', ""],
    [/  #demo-badge \{[^\n]*\n/, ""],
    [/  <span id="demo-badge"[^\n]*\n/, ""],
  ],
  "app/ui.js": [
    ["  const demo = !desktop || desktop.demo;\n", ""],
    ["  const pretend = demo ? new DemoLink(8) : null;\n  // Demo backups are pretend data and are not kept\n  const store = demo ? { save() {} } : { save: (name, bytes) => desktop.saveBackup(name, bytes) };\n",
     "  const store = { save: (name, bytes) => desktop.saveBackup(name, bytes) };\n"],
    ["link = demo ? pretend : await window.HIDLink.open();", "link = await window.HIDLink.open();"],
    ['  $("demo-badge").hidden = !demo;\n', ""],
  ],
};
const files = ["main.js", "preload.js", "package.json", "app/index.html", "app/core.js", "app/hid.js", "app/ui.js"];

fs.rmSync(stage, { recursive: true, force: true });
for (const f of files) {
  fs.mkdirSync(path.dirname(path.join(stage, f)), { recursive: true });
  fs.copyFileSync(path.join(root, f), path.join(stage, f));
}
fs.cpSync(path.join(root, "app", "assets"), path.join(stage, "app", "assets"), { recursive: true });
fs.cpSync(path.join(root, "build", "icon.ico"), path.join(stage, "build", "icon.ico"));

for (const [file, list] of Object.entries(changes)) {
  const p = path.join(stage, file);
  let text = fs.readFileSync(p, "utf8");
  for (const [from, to] of list) {
    const found = typeof from === "string" ? text.split(from).length - 1 : (text.match(new RegExp(from, "g")) || []).length;
    if (found !== 1) throw new Error(`${file}: expected one match, found ${found}: ${from}`);
    text = text.replace(from, to);
  }
  fs.writeFileSync(p, text);
}

// Proof: the word must not appear anywhere in what gets packaged
const leaks = [];
const walk = (dir) => fs.readdirSync(dir, { withFileTypes: true }).forEach((e) => {
  const p = path.join(dir, e.name);
  if (e.isDirectory()) return walk(p);
  if (/\.(png|ico)$/.test(e.name)) return;
  if (/demo|pretend/i.test(fs.readFileSync(p, "utf8"))) leaks.push(path.relative(stage, p));
});
walk(stage);
if (leaks.length) throw new Error("Demo code is still in: " + leaks.join(", "));

const electronVersion = require("./node_modules/electron/package.json").version;
const packager = path.join(root, "node_modules", ".bin", "electron-packager");
fs.mkdirSync(out, { recursive: true });
execFileSync(packager, [stage, "SNSwap", "--platform=win32", "--arch=x64", `--electron-version=${electronVersion}`,
  "--icon=" + path.join(stage, "build", "icon.ico"), "--out=" + out, "--overwrite"], { stdio: "inherit" });

const app = path.join(out, "SNSwap-win32-x64");
for (const f of ["READ ME FIRST.txt", "LICENSE-SNSwap.txt", "ARTWORK.txt"]) fs.copyFileSync(path.join(root, f), path.join(app, f));
fs.mkdirSync(downloads, { recursive: true });
const zip = path.join(downloads, "SNSwap-windows-beta.zip");
fs.rmSync(zip, { force: true });
execFileSync("zip", ["-rqX", zip, "SNSwap-win32-x64"], { cwd: out });
console.log("Built", app);
