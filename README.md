# Leisure-Suit-Larry

## TL;DR

* This repo takes apart the 1987 MS-DOS **Leisure Suit Larry in the Land of
  the Lounge Lizards**, the Sierra AGI adventure from many of our
  well-spent youths, to find out exactly how it ticks.
* The graphics extractor draws every picture and sprite the way the original
  did, and it has been checked pixel for pixel against the real game running
  in DOSBox.
* The logic decompiler turns the game's scripts back into readable code. Its
  command table matches the real interpreter, and the points add up to the
  full 222.
* Two remakes are under way: one for the desktop (C + SDL3) and one for the
  ZX Spectrum Next. Both are AGI interpreters that run **your own copy** of
  the original game.
* Larry was created by the legendary Al Lowe. Pay him a visit at
  [allowe.com](https://allowe.com/).

## Why?

Because some of us spent far too many evenings in the late 80s typing
things into a parser, guessing words, and getting very creative with our
save games. It seemed only right to go back and see how it all worked under
the hood. Then, having seen how it worked, it seemed only right to make it
run again on modern computers and on the Spectrum Next.

## How the original game is being analysed

Everything lives in [LSL1/Original_IBM](LSL1/Original_IBM). The tools are
Python 3.8 or newer with no extra packages, and they read your own copy of
the game. Anything they write goes to `extracted/`, which git ignores.

### Two sources

There are two copies of the 1987 IBM PC release:

* **Source 1**: the original two 360 KB floppy disks, with AGI interpreter
  v2.917.
* **Source 2**: a later repack that runs in DOSBox, with AGI interpreter
  v2.440.

The game data itself (pictures, sprites, scripts, sounds and the word list)
is byte for byte the same in both. Only the interpreter differs.

Two small tools help get the game running:

* [extract_disk.py](LSL1/Original_IBM/tools/extract_disk.py) pulls the files
  off the floppy disk images without changing them.
* [patch_loader.py](LSL1/Original_IBM/tools/patch_loader.py) makes a playable
  copy of Source 1 that runs in DOSBox without the original key disk. The
  file explains how Sierra's key-disk check and the decryption of the
  interpreter work.

### Graphics

[extract_graphics.py](LSL1/Original_IBM/tools/extract_graphics.py) draws
every background picture (plus its hidden priority screen) and every sprite,
and builds a little web page to browse them all. It can show each one as it
looked on EGA, CGA (RGB or composite monitor) and Hercules. The colour and
dither tables come straight out of the game's own driver files, quirks and
all. The EGA, CGA RGB and Hercules output was compared with screenshots of
the real game in DOSBox and matches pixel for pixel. The details are in
[GRAPHICS.md](LSL1/Original_IBM/docs/GRAPHICS.md).

### Gameplay logic

[agi_logic.py](LSL1/Original_IBM/tools/agi_logic.py) decompiles all of the
game's logic scripts into readable C-like code. Its list of commands was
checked against the command table inside the real interpreter (`--verify`
does this against your own files), and every command's argument count
matches. As a sanity check, all the points the scripts can award add up to
222, which is exactly the game's maximum score. Helper tools list the
parser's words, the inventory, and who uses each flag and variable.

### Docs

The findings are written up in [LSL1/Original_IBM/docs](LSL1/Original_IBM/docs):

* [README.md](LSL1/Original_IBM/docs/README.md): the tools and how to run them.
* [file-formats.md](LSL1/Original_IBM/docs/file-formats.md): how the data
  files are laid out.
* [GRAPHICS.md](LSL1/Original_IBM/docs/GRAPHICS.md): the picture and sprite
  formats and the display drivers.
* [gameplay.md](LSL1/Original_IBM/docs/gameplay.md): how the game works, from
  the main loop to money, the clock, inventory and scoring.
* [vocabulary.md](LSL1/Original_IBM/docs/vocabulary.md): how the parser's
  words and synonyms work, with every word in
  [vocabulary-list.md](LSL1/Original_IBM/docs/vocabulary-list.md).

## The remakes

Both remakes are AGI interpreters. Rather than rewriting each room by hand,
they run the game's own scripts, pictures and sprites from the owner's
original files, so the game plays the way it always did.

* [LSL1/Remake_SDL3](LSL1/Remake_SDL3): the desktop remake for macOS,
  Windows and Linux, in C with SDL3. It shows the game as EGA, CGA or
  Hercules did. See its [README](LSL1/Remake_SDL3/README.md) and
  [PLAN](LSL1/Remake_SDL3/PLAN.md).
* [LSL1/Remake_Spectrum_Next](LSL1/Remake_Spectrum_Next): the ZX Spectrum
  Next remake, a Z80 version of the interpreter. A Python script converts
  your game files into files for the SD card. See its
  [README](LSL1/Remake_Spectrum_Next/README.md) and
  [PLAN](LSL1/Remake_Spectrum_Next/PLAN.md).

Both are works in progress. Each PLAN.md shows where things are up to.

## Thanks

To Al Lowe for Larry, and for all the laughs. His site is
[allowe.com](https://allowe.com/). And to Sierra On-Line for the AGI engine
that ran so many of our favourite adventures.
