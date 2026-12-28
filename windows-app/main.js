// The desktop shell: one square window, access to the controller, and the backup files.
const { app, BrowserWindow, dialog, ipcMain, Menu, shell } = require("electron");
const fs = require("node:fs");
const path = require("node:path");

const demo = process.argv.includes("--demo");
const backups = () => path.join(app.getPath("userData"), "Backups");
const isPad = (device) => device.vendorId === 0x057e && device.productId === 0x2017;
let writing = false;

function createWindow() {
  const window = new BrowserWindow({
    width: 600,
    height: 600,
    useContentSize: true,
    resizable: false,
    maximizable: false,
    fullscreenable: false,
    title: "SNSwap",
    icon: path.join(__dirname, "app", "assets", "icon.png"),
    webPreferences: { preload: path.join(__dirname, "preload.js"), additionalArguments: demo ? ["--demo"] : [] },
  });

  // Only the SNES controller is made available to the page
  const session = window.webContents.session;
  session.setPermissionCheckHandler((_contents, permission) => permission === "hid");
  session.setDevicePermissionHandler(({ deviceType, device }) => deviceType === "hid" && isPad(device));

  // Nothing may open a new window or navigate away
  window.webContents.setWindowOpenHandler(({ url }) => {
    // no external links
    return { action: "deny" };
  });
  window.webContents.on("will-navigate", (event) => event.preventDefault());

  window.on("close", (event) => {
    if (!writing) return;
    event.preventDefault(); // never quit in the middle of a write
    shell.beep();
  });
  window.loadFile(path.join(__dirname, "app", "index.html"));
}

ipcMain.on("writing", (_event, value) => (writing = value === true));

ipcMain.handle("save-backup", (_event, name, bytes) => {
  if (!/^\d+-(factory|user)\.bin$/.test(name)) throw new Error("Unexpected backup name.");
  fs.mkdirSync(backups(), { recursive: true });
  // "wx" fails instead of replacing an earlier backup
  fs.writeFileSync(path.join(backups(), name), Buffer.from(bytes), { flag: "wx" });
});

ipcMain.handle("show-backups", () => {
  fs.mkdirSync(backups(), { recursive: true });
  return shell.openPath(backups());
});

ipcMain.handle("choose-backup", async (event) => {
  const { filePaths } = await dialog.showOpenDialog(BrowserWindow.fromWebContents(event.sender), {
    title: "Choose a file ending in -factory.bin, made before the problem",
    defaultPath: backups(),
    properties: ["openFile"],
    filters: [{ name: "Backups", extensions: ["bin"] }],
  });
  return filePaths[0] ? [...fs.readFileSync(filePaths[0])] : null;
});

app.whenReady().then(() => {
  if (process.platform !== "darwin") Menu.setApplicationMenu(null);
  createWindow();
});
app.on("window-all-closed", () => app.quit());
