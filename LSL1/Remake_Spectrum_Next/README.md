# Leisure Suit Larry for the ZX Spectrum Next

## TL;DR Summary

* A remake of the 1987 PC version of *Leisure Suit Larry in the Land of the
  Lounge Lizards* for the ZX Spectrum Next.
* It plays the game from **your own copy** of the PC game. A small Python
  script, `lslconv`, turns your files into two files for the SD card.
* The Next runs a Z80 version of Sierra's AGI interpreter, which runs the
  game's own scripts. See [PLAN.md](PLAN.md) for how it all fits together.
* Work in progress, but playable: the interpreter runs the whole game's
  scripts, and keeps step with the real PC interpreter cycle by cycle in
  every check so far (the title, the age quiz, walking the streets, typing,
  the menus, saving and restoring). The sound is the Tandy 1000's, on the
  Next's AY chips. Next: checking the whole game through.
* All the keys: [KEYS.md](KEYS.md) (and `KEYS.pdf` to print).

## Your own game files

You need the 1987 PC version (AGI). `lslconv` reads `LOGDIR`, `PICDIR`,
`VIEWDIR`, `SNDDIR`, `VOL.0`-`VOL.2`, `WORDS.TOK`, `OBJECT` and
`AGIDATA.OVL` from your game folder. For the text it uses the IBM EGA 8x8
font in `Original_IBM/ibm-ega__8x8.bin` (or `--font FILE`); without it the
Next's own letters are used.

## Play it on your Spectrum Next

1. Convert your game (Python 3.8 or newer):

   ```
   cd Converter
   python3 lslconv.py --game /path/to/your/game --out /path/to/sd-card
   ```

   This writes an `LSL1` folder.
2. Put `LSL1.NEX` (and `LSL1N.NEX` and `LSL1VIEW.NEX`, if you like) in
   that `LSL1` folder, at the top of the SD card.
3. Run `/LSL1/LSL1.NEX` from the Next's browser.

There are two versions, the same game with different letters:

| File | Text |
|---|---|
| `LSL1.NEX` | the IBM PC's font, as the original looks |
| `LSL1N.NEX` | the Next's own letters |

Saved games work in both.

It needs core 3.1.5 or later. An unexpanded Next (1MB) is enough.

It starts the game. So far you can watch the title, answer the age quiz,
walk Larry round, type commands ("look", "open door"), use the menus, see
what he's carrying, and save and restore games. The sound is the Tandy
1000's, on the Next's AY chips. [KEYS.md](KEYS.md) has every key (print
`KEYS.pdf`); the main ones:

| Key | What |
|---|---|
| the cursor keys (or Caps Shift + 5, 6, 7, 8) | walk, as the PC's arrow keys do; the same one again stops |
| 1-9 | walk too, as the Tandy's number keys (5 stops) |
| Symbol Shift + J / K | the sound quieter / louder (the Tandy's - and +) |
| Enter | Enter |
| Caps Shift + 1 (Edit) or Break | Esc (the menus) |
| Caps Shift + 3 (True Video) | Tab (what Larry is carrying) |
| Caps Shift + 0 (Delete) | backspace |
| Caps Shift + a letter | a capital |
| Symbol Shift + a key | the Spectrum's symbols |
| Inv Video (Caps Shift + 4), then 1-9 or 0 | the function keys F1-F9, F10 |
| Symbol Shift + Z, X, V, D, E, I, M, P | the PC's Alt keys (Alt-Z quits, Alt-X skips the quiz, Alt-D Sierra's debug mode) |
| Graph (Caps Shift + 9), then a letter | Ctrl and that letter (Ctrl-B the boss key, Ctrl-S sound) |
| Caps Shift + 2 (Caps Lock) | Scroll Lock: Sierra's trace window, in debug mode (each command the logic runs, one at a time; Symbol Shift + K, the +, runs on to the next logic call) |
| X in the age quiz | the right answer (a cheat the remake adds, as the desktop one does) |

The credits (Alt-V) end with one more box the remake adds: "Spectrum
Next remake Dec 2026 / Claude Opus 5.5".

### The picture viewer

`LSL1VIEW.NEX` is a separate program for looking at the game's pictures and
views (put it in the same `LSL1` folder). V switches between them.

| Key | Pictures | Views |
|---|---|---|
| P or cursor right | the next picture | the next view |
| O or cursor left | the picture before | the view before |
| A or cursor down | | the next loop |
| Q or cursor up | | the loop before |
| Space | the visual or the priority screen | stop or start the animation |
| M | | the next cel |
| B | | the background colour |
| V | the views | the pictures |

### Saved games

Saves use the PC's own file format, so a game saved on the Next restores
in the DOS game (and in the desktop remake), and the other way round. The
Next pretends to be a PC with one drive, C:, which is the `LSL1` folder.
The game starts in `C:\` (the PC game started in `C:\SIERRA`), so saves
go straight in the `LSL1` folder, called `lllllsg.1` to `lllllsg.12`. You can
type another directory, such as `\SIERRA`, when it asks. To carry on a game
from DOSBox, copy its save file into `LSL1`. The newest save
is picked first in the list, if your Next has a clock to date the files.

The priority screen is what the game uses for depth (which things Larry
walks in front of or behind) and for walls and other lines he can't cross.

## Build it

```
pip3 install zxbasic           # Boriel's zxbasm assembler
cd Engine
./build.sh                     # makes build/LSL1.NEX, build/LSL1N.NEX and build/LSL1VIEW.NEX
```

To check it without a Next (`pip3 install z80 pillow`): run `lslconv.py`
with no options (it writes to `Engine/build/sd`), build, then
`python3 test/run_nex.py`. It runs the program on a model of the Next,
checks it loaded your game properly, checks every picture and every view
against `Original_IBM/tools/extract_graphics.py` byte for byte, tries the
keys and saves screenshots in `Engine/build/shots`.

`python3 test/lockstep.py --keys "..."` checks the interpreter against the
real one. It runs the PC interpreter under `Original_IBM/tools/agisim.py`
(needs `pip3 install unicorn`) with the keys you give it, then runs the
Next's program on the model with exactly the same keys and timer ticks,
and compares the variables, flags, objects and the picture buffer after
every cycle. For example, the title and the age quiz:

```
python3 test/lockstep.py --cycles 1500 --keys "{wait 100}{enter}{wait 100}{enter}{wait 100}30{enter}{wait 150}a{wait 150}{enter}{wait 150}a{wait 150}{enter}"
```

It plays as a Tandy, as the Next does (`--machine pc` for the PC
speaker version). `--sound` also compares every byte both send to the
Tandy's sound chip, tick by tick, and checks the Next's AYs follow them.

`--shot N ...` saves screenshots of the Next at those cycles, and
`--shot-keys` one each time a key comes while it waits for one.

`--saves DIR` keeps the saved games each side writes (the PC's in
`DIR/agisim`, the Next's in `DIR/next`), and `--seed FILE ...` puts
saved games in both first. `python3 test/savecmp.py A B` compares two saved
games block by block. For example, save a game in both, then compare them:

```
python3 test/lockstep.py --saves /tmp/sv --cycles 20 --keys "{wait 60}{alt-x}{wait 5}{enter}{wait 20}{enter}{wait 40}{f5}{wait 5}{enter}{wait 5}{enter}{wait 5}test{enter}{wait 5}{enter}{wait 20}"
python3 test/savecmp.py /tmp/sv/agisim/lllllsg.1 /tmp/sv/next/lllllsg.1
```

### The whole game

`test/playthrough.sh` plays LSL1 from start to finish in lockstep with
the real interpreter: about 30,000 cycles, a few minutes. Part 1
(`test/walkthrough1.keys`) goes from the start to the casino and saves
the game. Part 2 (`test/walkthrough2.keys`) restores the Next's save and
plays on through Fawn, the wedding, the pills, Faith and the penthouse to
Eve, the ending (217 of 222 points) and the game's own quit, comparing the
sound chip bytes too. It uses Sierra's debug mode (Alt-D) to jump between
rooms (`tp`) and stand in the right spot (`position`), so it is quick, not
a fair play.

The key scripts are made from the readable steps in
`test/walkthrough1.txt` and `walkthrough2.txt` by `test/walkthrough.py`,
which plays each step in agisim, clears the message boxes and prints what
the game said. Edit a step, rebuild the keys (part 2 needs part 1's save
in its `--saves` folder first) and run the check again:

```
python3 test/walkthrough.py test/walkthrough1.txt test/walkthrough1.keys --saves /tmp/w1
python3 test/walkthrough.py test/walkthrough2.txt test/walkthrough2.keys --saves /tmp/w1
test/playthrough.sh
```

## What's here

| Folder | What |
|---|---|
| `Converter/` | `lslconv.py` and [FORMAT.md](Converter/FORMAT.md), the layout of the files it writes |
| `Engine/src/` | the Z80 program |
| `Engine/tools/` | `make_nex.py`, which packs the program into a `.nex`; `keysheet.py`, which makes `KEYS.pdf` from `KEYS.md` (`pip3 install reportlab`) |
| `Engine/test/` | `run_nex.py`, the model of the Next and the checks; `lockstep.py`, the check against the real interpreter; `savecmp.py`, which compares saved games; `walkthrough*.txt/.keys`, `walkthrough.py` and `playthrough.sh`, the whole-game check |
