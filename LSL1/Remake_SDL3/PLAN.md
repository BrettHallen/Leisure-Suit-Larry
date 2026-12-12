# Desktop remake plan (C11 + SDL3)

## TL;DR

* The remake is an **AGI interpreter written in C**, a port of the one Sierra
  shipped with LSL1 (version 2.917, 1 Dec 1987). It runs the game's own scripts
  straight from your copy of the game, like ScummVM does. Brett chose this on
  2026-12-11.
* Everything the player sees and hears (pictures, sprites, text, scripts,
  sounds) is read from **your own game files at run time**. The repo holds only
  new code, tools and notes.
* It shows the game the way each original display did: **EGA** (also VGA and
  Tandy), **CGA on an RGB monitor**, **CGA on a composite monitor**, and
  **Hercules**.
* Every step is checked against the original. Graphics are checked against the
  Python extractor (itself checked in DOSBox). The interpreter will be checked
  cycle by cycle against the real interpreter running in an emulator.
* Step 1 (files, pictures, views, display modes, a viewer) is done and passes
  948 out of 948 checks.
* Step 2 is done: `Original_IBM/tools/agisim.py` runs the real interpreter
  headless as the reference (see `Original_IBM/docs/interpreter.md`).
* Step 3 is under way: the C interpreter runs in lockstep with the original
  for 400+ cycles (title, age check, skipping the quiz, walking the first
  streets), picture buffer included. `build/lsl1` now plays that far in a
  window (EGA, message boxes drawn as the original, the IBM ROM font).
* Menus, the inventory, show.obj, restart and save/restore are done and
  checked in lockstep. Saved games use the original's file format: a save
  made by the original restores in the port and the other way round, and
  the port's save files match the original's byte for byte (apart from
  memory addresses).

## Why an interpreter

LSL1's rules are not machine code. They are 46 bytecode scripts (LOGIC
resources) that Sierra's interpreter runs. So "porting the logic" here means
porting the interpreter: the 174 action commands, 19 tests, the parser, the
animated objects, text windows and sound. Once that works, every room plays
as it did in 1987, quirks included, and none of the game's rules or text has
to go into the repo.

## How the code is laid out

```
Remake_SDL3/
  CMakeLists.txt     builds lslcore, the headless tools and the game
  src/core/          no SDL: anything with a C compiler can use it
    files.c          reads files from the game folder, ignoring case
    resource.c       LOGDIR/PICDIR/VIEWDIR/SNDDIR and VOL.0-2
    drvtab.c         pen shapes and CGA/Hercules tables from AGIDATA.OVL
    picture.c        picture drawing (visual + priority, 160x168)
    view.c           views: loops and run-length cels
    display.c        the EGA, CGA RGB, CGA composite and Hercules drivers
    agi.c            interpreter state, main cycle, timer and key events
    logic.c          logic scripts: loading, messages, tests, the runner
    cmds.c           the action commands, pictures and new.room
    objs.c           animated objects: drawing, motion, priority, control
    text.c           text, message boxes, the input line and the parser
    trace.c          the debug trace window (Scroll Lock)
    sound.c          the sound player (PC speaker and Tandy paths)
    synth.c          makes the samples: Tandy sound chip, PC speaker
    render.c         the game screen: picture, text, message box (EGA so far)
    font.c           loads the 8x8 ROM font file; public domain stand-in
    save.c           saved games (original format), the script, save screens
  src/app/main.c     SDL3 window, keys, timer, settings; the game or --viewer
  tools/lslshot.c    headless screenshots for the checks
  tools/lslrun.c     runs the interpreter headless from a key script
  test/              checks against the original (Python 3.8+, stdlib)
```

Comments in the core name the original's code addresses (AGI file offsets,
`*_GRAF.OVL` offsets, AGIDATA.OVL `DS:` offsets) so each routine can be
compared with the disassembly.

## Steps

| Step | What | How it is checked | State |
|---|---|---|---|
| 1 | Game folder, resources, pictures, views, all four display modes, a viewer | `test/check_graphics.py`: every picture (visual and priority) and every view cel in every mode, pixel for pixel against `extract_graphics.py` | Done, 948/948 |
| 2 | A reference: run the real v2.917 interpreter headless in an emulator (Unicorn), with scripted keys and a fixed clock, and dump its state every cycle | `agisim.py --selftest`: boots, title picture matches, clock, Enter reaches the age check | Done |
| 3 | Interpreter core: logic bytecode, variables, flags, all commands and tests, rooms, animated objects (movement, cycling, priority, control lines) | `lslrun` (headless) and the emulator run the same keys; variables, flags, objects and the 160x168 buffer are compared after every cycle (`test/lockstep.py`) | In progress: 400+ cycles match |
| 4 | Text and input: status line, message boxes, typed commands and the parser, menus, inventory, the boss-key screen | Same lockstep, plus screenshots of each mode | Done for all displays. CGA RGB and composite screens are pixel-exact against the original in DOSBox. Hercules screens (rooms, walking, message boxes, the ENTER COMMAND box, menus, inventory, save/restore, age quiz) are dot-for-dot against the original under emulation (`test/lockstep.py --display herc --screen`) |
| 5 | Sound: PC speaker (one voice) and PCjr/Tandy (three voices + noise) | Tones and timing compared with the original under emulation | Done: every write to the speaker and the chip matches the original, tick for tick (`test/lockstep.py --sound`, PC and Tandy). Pitch checked in the samples |
| 6 | Save and restore, settings, full screen, release builds for macOS, Windows and Linux | Saves compared with the original's (`test/savecmp.py`), restores checked in lockstep; Brett plays it on his own machines | Save/restore done. Release packing (`dist/`) and the workflow (`dist/ci/`) ready; Linux and Windows (MinGW) builds checked |

## Things to decide with Brett along the way

* **Font.** Decided 2026-12-11: EGA/CGA text uses `Original_IBM/ibm-ega__8x8.bin`
  (IBM's 8x8 ROM font from github.com/spacerace/romfont; its first 128
  characters are the same as the IBM PC V2/V3 CGA font). Brett keeps it in the
  repo. Hercules will use the game's own `HGC_FONT`. A public domain stand-in
  (font8x8 by Daniel Hepper) is used if no font file is found.
* **Speed.** AGI runs a script cycle every *n* twentieths of a second (the
  speed menu). The remake should keep that timing; the default speed is a
  choice. One detail: even on a very fast PC the original waits at least one
  timer tick per cycle, so "fastest" is at most 60 cycles a second. The port
  does the same.
* **Sound.** PC speaker, Tandy, or both switchable while playing like the
  display modes. (The Spectrum Next remake uses Tandy only.)
* **Saved games.** Decided 2026-12-11: the original's file format. The
  pretend PC has one drive, C:, which is a `saves` folder in the pref path
  (or `saves=` in `settings.txt`). Brett chose (2026-12-12) that the save
  screens start at `C:\`, like the Next remake, not in `\SIERRA`.

## Running the checks

```
cd LSL1/Remake_SDL3
cmake -S . -B build && cmake --build build
python3 test/check_graphics.py
```

For the interpreter, run the same keys through the original (in the
emulator) and the port, and compare every cycle:

```
python3 test/lockstep.py --keys "{wait 60}{enter}{wait 60}{enter}" --cycles 200
```

It needs `unicorn` (`pip install unicorn`) for `agisim.py`.

To check saved games, give both a save folder. This saves in slot 1 on the
first street and compares the two files:

```
python3 test/lockstep.py --saves build/sv --cycles 20 --keys "{wait 60}{alt-x}{wait 5}{enter}{wait 20}{enter}{wait 70}{f5}{wait 10}{enter}{wait 10}{enter}{wait 10}test{enter}{wait 10}{enter}{wait 10}"
python3 test/savecmp.py build/sv/agisim/lllllsg.1 build/sv/port/lllllsg.1
```

`--seed FILE` puts a saved game in both save folders first, to check
restoring (F7) the same way.

The checks read the game from `../Original_IBM/Game_Files/Game` and imports the
extractor from `../Original_IBM/tools`. It takes about 20 seconds.

One gap: no LSL1 picture uses the pen (`F9`/`FA` commands), so the brush and
splatter code is ported but not exercised by this game's data.
