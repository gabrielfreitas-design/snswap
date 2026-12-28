# SNSwap for Windows

Unofficial, not affiliated with Nintendo.

The same app as the Mac version, built with Electron.

**Status: not yet tested on Windows.** The controller logic passes simulated tests. The
Bluetooth connection has not been run against a real controller.

## Build

Needs Node.js 20 or later. `npm install` downloads Electron (about 100 MB).

    npm install
    npm test          # simulated controller, no hardware
    npm run demo      # the app with a pretend controller
    npm start         # the app with a real controller (works on a Mac too)
    npm run build     # makes ../consumer/SNSwap-win32-x64/SNSwap.exe

The build also zips that folder to `../app-downloads/SNSwap-windows-beta.zip`. The `.exe` needs the files next to it.

## For Windows users

1. Charge the controller and leave it on the charger. Put the console to sleep.
2. Settings > Bluetooth & devices > Add device. Hold SYNC on the controller.
3. Close Steam, which can take over game controllers.
4. Open `SNSwap.exe`. The app is not signed, so Windows may warn you: **More info > Run anyway**.

Backups are saved in `%APPDATA%\SNSwap\Backups`. Do not share them.

**Risk:** this writes to the controller's memory. A failed write could leave it unusable, and
there is no known repair.

## License

MIT for the code, see `LICENSE-SNSwap.txt`. The controller drawings and app icon are not covered, see `ARTWORK.txt`. The packaged app also includes Electron's own licenses.
