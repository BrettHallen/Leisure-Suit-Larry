# Leisure Suit Larry 1: desktop remake

## TL;DR Summary

* A remake of the 1987 MS-DOS **Leisure Suit Larry in the Land of the Lounge
  Lizards** for macOS, Windows and Linux, in C with SDL3.
* It plays from **your own copy** of the original game. Point it at the
  folder once and it remembers it.
* It shows the game as EGA, CGA (RGB or composite monitor) or Hercules did.
* Work in progress. Right now it is a viewer for the pictures and sprites.
  The plan is in [PLAN.md](PLAN.md).

## Your own game files

The remake needs these files from the original game folder (upper or lower
case is fine, and the folder can be one or two levels further in):

`LOGDIR`, `PICDIR`, `VIEWDIR`, `SNDDIR`, `VOL.0`, `VOL.1`, `VOL.2`, `OBJECT`,
`WORDS.TOK`, `AGIDATA.OVL`

It reads them as they are and never changes them. It was built and checked
with the 1987 release (interpreter 2.917).

## Building

You need a C compiler and CMake 3.16 or newer. If SDL3 isn't installed, CMake
downloads and builds it the first time.

```
cd LSL1/Remake_SDL3
cmake -S . -B build
cmake --build build
```

Then run `build/lsl1` (on macOS, `build/lsl1.app`). You can also pass the game
folder: `build/lsl1 ../Original_IBM/Source1/Game`.

## Keys (viewer)

| Key | Does |
|---|---|
| Left / Right | previous / next picture (or view) |
| Tab | switch between pictures and views |
| Up / Down | previous / next loop of a view |
| P | visual or priority screen |
| M | next display mode: EGA, CGA RGB, CGA composite, Hercules |
| F9 | square pixels on or off (off = 4:3, like a PC monitor) |
| Alt+Enter | full screen |
| O | choose the game folder again |
| Esc | quit |

Settings are kept in `settings.txt` in your user folder (SDL's "pref path").

## Checks

`test/check_graphics.py` draws every picture and view in every display mode
and compares each pixel with the extractor in `../Original_IBM/tools`, which
was checked against the real game in DOSBox. See [PLAN.md](PLAN.md).
