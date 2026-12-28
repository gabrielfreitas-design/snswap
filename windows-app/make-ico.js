// Wraps app/assets/icon-256.png in a Windows .ico file.
const fs = require("node:fs");
const png = fs.readFileSync("app/assets/icon-256.png");
const header = Buffer.alloc(22);
header.writeUInt16LE(1, 2); // type: icon
header.writeUInt16LE(1, 4); // one image
header.writeUInt16LE(1, 10); // colour planes (width and height 0 mean 256)
header.writeUInt16LE(32, 12); // bits per pixel
header.writeUInt32LE(png.length, 14);
header.writeUInt32LE(22, 18); // image starts after the header
fs.mkdirSync("build", { recursive: true });
fs.writeFileSync("build/icon.ico", Buffer.concat([header, png]));
