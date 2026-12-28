# SNES controller region icon tool

Changes which icon a Nintendo Switch shows for a Switch Online SNES controller: purple
(American) or coloured (European / Japanese) buttons. It does not repaint the controller.

**Risk:** this writes to the controller's memory. A failed write could leave it unusable,
and there is no known repair. Unofficial, not affiliated with Nintendo. Use at your own risk.

## With an AI agent (Claude Code, Codex, Gemini CLI)

Unzip, open a terminal in this folder, start your agent and say:
"Follow AGENTS.md and help me change my SNES controller's icon."

## By hand (tested on macOS)

    python3 -m venv .venv
    .venv/bin/pip install -r requirements.txt

Connect the controller over Bluetooth, keep it charging, and put the Switch to sleep.

    .venv/bin/python snes_variant.py info      # reads only
    .venv/bin/python snes_variant.py backup    # reads only
    .venv/bin/python snes_variant.py set us    # purple; asks you to type yes
    .venv/bin/python snes_variant.py set eu    # coloured
    .venv/bin/python snes_variant.py set jp    # coloured (Japan, inferred)

Then restart the Switch and pair the controller again.

To recover: `.venv/bin/python snes_variant.py restore backups/<name>-factory.bin`
(works only while the controller still connects; not tested on a real damaged controller).

| Value at 0x605C | Icon on the Switch |
|---|---|
| 0x00 | Purple (US) |
| 0x01 | Coloured (probably Japan) |
| 0x02 | Coloured (Europe) |

Tested on one controller. Linux and Windows are untested. Do not share your `backups` folder.

## License

MIT, see `LICENSE`. This tool contains no artwork.
