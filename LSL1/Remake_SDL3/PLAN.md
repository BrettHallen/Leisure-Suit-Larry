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
  src/app/main.c     SDL3 window, keys, settings (for now: the viewer)
  tools/lslshot.c    headless screenshots for the checks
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
| 3 | Interpreter core: logic bytecode, variables, flags, all commands and tests, rooms, animated objects (movement, cycling, priority, control lines) | `lslrun` (headless) and the emulator run the same keys; variables, flags, objects and the 160x168 buffer are compared after every cycle | |
| 4 | Text and input: status line, message boxes, typed commands and the parser, menus, inventory, the boss-key screen | Same lockstep, plus screenshots of each mode | |
| 5 | Sound: PC speaker (one voice) and PCjr/Tandy (three voices + noise) | Tones and timing compared with the original under emulation | |
| 6 | Save and restore, settings, full screen, release builds for macOS, Windows and Linux | Brett plays it on his own machines | |

## Things to decide with Brett along the way

* **Font.** The EGA/CGA game text used the PC's ROM font, which is not in the
  game files. Hercules has `HGC_FONT` in the game folder. Options: an openly
  licensed 8x8 font that looks the same, or read a font from a file the owner
  supplies.
* **Speed.** AGI runs a script cycle every *n* twentieths of a second (the
  speed menu). The remake should keep that timing; the default speed is a
  choice.
* **Sound.** PC speaker, Tandy, or both switchable while playing like the
  display modes. (The Spectrum Next remake uses Tandy only.)
* **Saved games.** Whether saves should be compatible with the original's
  save files (nice for testing, more work).

## Running the checks

```
cd LSL1/Remake_SDL3
cmake -S . -B build && cmake --build build
python3 test/check_graphics.py
```

The check reads the game from `../Original_IBM/Source1/Game` and imports the
extractor from `../Original_IBM/tools`. It takes about 20 seconds.

One gap: no LSL1 picture uses the pen (`F9`/`FA` commands), so the brush and
splatter code is ported but not exercised by this game's data.
