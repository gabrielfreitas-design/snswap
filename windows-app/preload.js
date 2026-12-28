// The few things the page may ask of the computer.
const { contextBridge, ipcRenderer } = require("electron");

contextBridge.exposeInMainWorld("desktop", {
  demo: process.argv.includes("--demo"),
  saveBackup: (name, bytes) => ipcRenderer.invoke("save-backup", name, bytes),
  showBackups: () => ipcRenderer.invoke("show-backups"),
  chooseBackup: () => ipcRenderer.invoke("choose-backup"),
  setWriting: (value) => ipcRenderer.send("writing", value),
});
