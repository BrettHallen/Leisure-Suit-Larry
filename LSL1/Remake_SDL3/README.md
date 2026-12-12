# Leisure Suit Larry 1: desktop remake

## TL;DR Summary

* A remake of the 1987 MS-DOS **Leisure Suit Larry in the Land of the Lounge
  Lizards** for macOS, Windows and Linux, in C with SDL3.
* It plays from **your own copy** of the original game. Point it at the
  folder once and it remembers it.
* It shows the game as EGA, CGA (RGB or composite monitor) or Hercules did.
* Work in progress. It plays in EGA, CGA and Hercules, with menus, the
  inventory, restarting, saving and restoring games, and sound (PC speaker
  or Tandy). If the game reaches something the
  remake can't do yet, it stops with a note. The plan is in
  [PLAN.md](PLAN.md).

## Your own game files

The remake needs these files from the original game folder (upper or lower
case is fine, and the folder can be one or two levels further in):

`LOGDIR`, `PICDIR`, `VIEWDIR`, `SNDDIR`, `VOL.0`, `VOL.1`, `VOL.2`, `OBJECT`,
`WORDS.TOK`, `AGIDATA.OVL`

It reads them as they are and never changes them. The first time, it copies
them (and the ROM font, if it finds one) into its own folder, next to
`settings.txt`, and plays from that copy. That way macOS only asks once
for access to a protected folder such as Documents. To use a different copy
of the game, press O in the viewer or give the folder on the command line. It was built and checked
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
folder: `build/lsl1 ../Original_IBM/Game_Files/Game`. Add `--viewer` for the
picture and sprite viewer.

## Font

The game's text used the PC's own ROM font. The remake reads it from
`ibm-ega__8x8.bin` (from github.com/spacerace/romfont), which it looks for in
the game folder and up to two folders above it, so
`LSL1/Original_IBM/ibm-ega__8x8.bin` is found, and copies it with the game
files. A `font=` line in
`settings.txt` can point somewhere else. Without one it uses a stand-in font.

## Display

Press **Alt+G** (Option+G on a Mac) in the game to step through EGA, CGA
RGB, CGA composite and Hercules. The room is drawn again the way restoring a saved
game does it. If a message box is up, the switch happens once it closes.
This is a remake addition: the original picked the display once, at
start-up. The game remembers the last choice. The viewer's M key and
`mode=` in `settings.txt` set it too: 0 EGA, 1 CGA RGB, 2 CGA composite,
3 Hercules. The window title says which one.

* **CGA composite** is what LSL1 shows on a CGA card by default. A
  composite monitor blends each group of 4 dots into one "artifact" colour,
  so a 4-colour mode shows up to 16. The remake works the colours out the
  way DOSBox 0.74 does, smoothing included, so it looks the same as there.
* **CGA RGB** is the plain 4-colour look (blue background, green, red,
  brown), which the original gives with `-r`.
* **Hercules** is black and white at 720x348, with the game's own
  `HGC_FONT` letters (it needs that file from the game folder). It works a
  bit differently, as the original did: there is no input line at the
  bottom. Start typing and an ENTER COMMAND box opens, and the game waits
  while you type.

## Sound

The game plays its sounds the way the original did, at the same moments
and for the same time. Press **Alt+S** (Option+S on a Mac) to switch
between two computers, with any display (Alt+G still picks that):

* **IBM PC** (the default): the PC speaker, one voice.
* **Tandy 1000**: its 3-voice sound chip with the noise voice, so the tunes
  have all their parts. The game acts as it did on a Tandy: `+` or `=`
  turns the sound up and `-` turns it down (so you can't type those), and
  the number keys walk Larry.

A tune that is playing stops when you switch. Both switches are remake
additions: the original picked the computer and the display once, at
start-up, and a real Tandy showed its own 16-colour screen, not CGA or
Hercules. The game remembers the choice (`sound=` in `settings.txt`: 0 PC,
1 Tandy). The window title says which one is on. F2 still turns the sound
on and off, as in the original. The CGA "Graphics Mode" (Ctrl+R) menu item
is there only on the PC, as in the original.

## Keys (game)

Keys go to the game as they did on a PC: arrows (or the number pad with Num
Lock off) walk, type commands and press Enter, Alt+letter and F1-F10 do what
the game says. These keys belong to the remake:

| Key | Does |
|---|---|
| Alt+Enter | full screen |
| F11 | square pixels on or off (off = 4:3, like a PC monitor) |
| Alt+G | next display: EGA, CGA RGB, CGA composite, Hercules |
| Alt+S | computer: IBM PC (PC speaker) or Tandy 1000 (3-voice sound) |
| Alt+T | the same as Scroll Lock, for keyboards that don't have one (a Mac's) |

One addition that isn't in the original: in the age quiz, press **X** and it
counts as the right answer. To play the quiz straight, put `quiz_cheat=0` in
`settings.txt`. (The game's own Alt+X skip still works too.)

The game's credits (Alt+V, and when debug mode goes on) end with one more
box, the remake's own credit.

Sierra's debug mode is still in the game (Alt+D; see
`Original_IBM/docs/debug-mode.md`). With it on, **Scroll Lock** (or Alt+T)
opens the interpreter's trace window, as on a PC: the game stops before
each command of its scripts and shows it. Any key runs the next one, `+`
skips the rest of that script, and Scroll Lock (or Alt+T) closes it. The
test names are one off (`greatern` shows as "greaterv"): that slip is in
the original's list too, and is kept.

## Saved games

Saving (F5) and restoring (F7) work as in the original, with the same screens
and the same file format, so saves can go back and forth between the remake
and the original (in DOSBox, say).

The remake pretends to be a PC with one drive, C:. Its "C:" is a `saves`
folder next to `settings.txt`, and the save screens start at `C:\` (the
`saves` folder itself), as the Spectrum Next remake does. On a real PC they
started in the game's own folder, usually `\SIERRA`. Saves are called
`lllllsg.1` to `lllllsg.12`. To use a save from DOSBox, copy it into
`saves`. A `saves=` line in `settings.txt` can point "C:" somewhere else.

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

## Release builds

`dist/package.sh BUILD OUT macos|windows|linux` packs a build for players,
with `dist/README.txt`, `dist/NOTICE.txt` and SDL's licence. No game files
go in. `dist/ci/lsl1-desktop.yml` is a GitHub workflow that builds and
packs all three on every push to `LSL1/Remake_SDL3`, and publishes a GitHub
Release for a tag like `lsl1-v1.0`. Copy it to `.github/workflows/` to use
it. `lsl1 --version` says which version it is (`-DLSL_VERSION=...`).

The app icon is the title screen (from Brett's screenshot). The files are in
`icon/`, and `icon/make_icons.py` makes them again from `icon/title.png`.

## Licence

The remake's code is public domain ([LICENSE](LICENSE), the Unlicense).
SDL 3 and the IBM ROM font that ship with the downloads keep their own
terms (see `dist/NOTICE.txt`).

## Checks

`test/check_graphics.py` draws every picture and view in every display mode
and compares each pixel with the extractor in `../Original_IBM/tools`, which
was checked against the real game in DOSBox. See [PLAN.md](PLAN.md).

`test/lockstep.py` runs the same keys through the original interpreter (in an
emulator) and through the remake's interpreter, and compares them after every
game cycle. With `--saves` it also keeps the saved games each one writes, and
`test/savecmp.py` compares two saved games block by block. With `--sound`,
`test/lockstep.py` also compares every write to the sound hardware (`--machine pc` or
`--machine tandy`).
