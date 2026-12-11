# Leisure Suit Larry for the ZX Spectrum Next

## TL;DR Summary

* A remake of the 1987 PC version of *Leisure Suit Larry in the Land of the
  Lounge Lizards* for the ZX Spectrum Next.
* It plays the game from **your own copy** of the PC game. A small Python
  script, `lslconv`, turns your files into two files for the SD card.
* The Next runs a Z80 version of Sierra's AGI interpreter, which runs the
  game's own scripts. See [PLAN.md](PLAN.md) for how it all fits together.
* Work in progress. Step 1 is done: a viewer that draws the game's 43
  pictures exactly as the PC does.

## Your own game files

You need the 1987 PC version (AGI). `lslconv` reads `LOGDIR`, `PICDIR`,
`VIEWDIR`, `SNDDIR`, `VOL.0`-`VOL.2`, `WORDS.TOK` and `OBJECT` from your game
folder.

## Play it on your Spectrum Next

1. Convert your game (Python 3.8 or newer):

   ```
   cd Converter
   python3 lslconv.py --game /path/to/your/game --out /path/to/sd-card
   ```

   This writes an `LSL1` folder.
2. Put `LSL1.NEX` in that `LSL1` folder, at the top of the SD card.
3. Run `/LSL1/LSL1.NEX` from the Next's browser.

It needs core 3.1.5 or later. An unexpanded Next (1MB) is enough.

For now it's a picture viewer:

| Key | Does |
|---|---|
| P or cursor right | the next picture |
| O or cursor left | the picture before |
| Space | the visual screen or the priority screen |

The priority screen is what the game uses for depth (which things Larry
walks in front of or behind) and for walls and other lines he can't cross.

## Build it

```
pip3 install zxbasic           # Boriel's zxbasm assembler
cd Engine
./build.sh                     # makes build/LSL1.NEX
```

To check it without a Next (`pip3 install z80 pillow`): run `lslconv.py`
with no options (it writes to `Engine/build/sd`), build, then
`python3 test/run_nex.py`. It runs the program on a model of the Next,
checks it loaded your game properly, checks every picture against
`Original_IBM/tools/extract_graphics.py` byte for byte, tries the keys and
saves screenshots in `Engine/build/shots`.

## What's here

| Folder | What |
|---|---|
| `Converter/` | `lslconv.py` and [FORMAT.md](Converter/FORMAT.md), the layout of the files it writes |
| `Engine/src/` | the Z80 program |
| `Engine/tools/` | `make_nex.py`, which packs the program into a `.nex` |
| `Engine/test/` | `run_nex.py`, the model of the Next and the checks |
