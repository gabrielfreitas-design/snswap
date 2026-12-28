# SNSwap

Choose which SNES controller your Switch and Switch 2 show: North America, Europe or Japan.

Downloads for Mac and Windows are on the Releases page.

## What is here

| Folder | What it is | Build or run |
| --- | --- | --- |
| `app-source/` | Mac app (Swift) | `sh build.sh` (Apple silicon, Command Line Tools) |
| `windows-app/` | Windows app (Electron) | `npm install`, `npm test`, `npm run build` |
| `snes-variant-tool/` | Python script | see its README |

The controller drawings and app icon are not included. The images here are placeholders.

## Warning

This changes one setting in the controller's memory. If the write fails, the controller could stop working for good. SNSwap backs up first. Never share your backup files: they contain your controller's serial number.

## License

The code is released under the MIT license. See `LICENSE` and `ARTWORK.txt`. Independent project, not affiliated with or endorsed by Nintendo. Nintendo and Nintendo Switch are trademarks of Nintendo, used here only to say what the software works with. No Nintendo code, firmware or artwork is included.
