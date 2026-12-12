# LSL1 (1987 IBM) analysis docs

## TL;DR

* [game-files.md](game-files.md): how to set up `Game_Files/Game` from
  your own disk images.
* [file-formats.md](file-formats.md): how the data files are laid out
  (directories, VOL archives, logic bytecode, OBJECT, WORDS.TOK).
* [GRAPHICS.md](GRAPHICS.md): picture and view formats.
* [vocabulary.md](vocabulary.md): how the parser's words and synonym groups work.
  [vocabulary-list.md](vocabulary-list.md) lists every word.
* [gameplay.md](gameplay.md): how the game works: the main loop, every
  room's logic, money, clock, inventory, scoring and the overall flow.
* [interpreter.md](interpreter.md): the 1987 interpreter itself: timing,
  where it keeps its state, and `agisim.py`, which runs it headless as a
  reference for the remake.
* [save-format.md](save-format.md): the saved game file format.
* [game-screen.md](game-screen.md): message boxes, status and input lines,
  menus and text on EGA, CGA and Hercules.
* [sound.md](sound.md): the SOUND format and how the player drives the PC
  speaker and the Tandy sound chip.
* [debug-mode.md](debug-mode.md): Sierra's debug mode (Alt-D): every key and
  typed command, the status-line marks, the interpreter's trace window and
  what it costs in memory.
* Run the tools from `../tools/` with Python 3.8 or newer. They read your
  own copy of the game from `../Game_Files/Game` by default and write results
  to `../extracted/`, which git ignores. Never commit anything from there.

## Tools

| Tool | What it does |
|------|--------------|
| `agi_resources.py` | Reads the directory and VOL files. Run it to list every resource. Shared by the graphics tools. |
| `agi_words.py` | Prints the parser dictionary, one line per synonym group. `--md` writes the full list to `../docs/vocabulary-list.md`. |
| `agi_object.py` | Prints the inventory items and their starting rooms. |
| `agi_logic.py` | Decompiles every logic into a C-like script in `../extracted/logic/`. `--verify` checks the command table against your AGIDATA.OVL. `--raw-names` shows v0/f0 instead of names like `room_no`. |
| `agi_xref.py` | Writes `../extracted/xref.txt`: per logic, its exits, items, score awards and phrases, plus who uses each flag and variable. |
| `agi_commands.py` | The command names and argument types (a module, not a script). |
| `agisim.py` | Runs the real interpreter headless on an emulated 8086 (needs `pip install unicorn`). Scriptable keys, state dump every cycle. `--selftest` checks it. See [interpreter.md](interpreter.md). |

Quick start:

```
cd tools
python3 agi_logic.py --verify
python3 agi_logic.py
python3 agi_xref.py
```
