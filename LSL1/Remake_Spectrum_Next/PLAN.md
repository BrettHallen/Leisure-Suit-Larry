# The Spectrum Next remake: the plan

## TL;DR

* We port **the AGI interpreter** to the Next in Z80 assembly, and it runs
  **the game's own scripts** (the logic bytecode) from your copy of the game.
  That is how the 1987 PC version worked, so the game plays the same, quirks
  and all. The analysis in `Original_IBM/docs` tells us what each part must do.
* A Python script, **lslconv**, packs your game's files into two files for
  the SD card. The whole game (about 450K) sits in the Next's memory, so it
  never waits for the SD card while you play.
* The screen is **Layer 2 at 320x256** with 256 colours. The PC's 320x200
  EGA screen fits inside it exactly, with the same 16 colours and 8x8
  letters (40 columns, 25 lines).
* It runs on an **unexpanded Next** (1MB) with core 3.1.5 or later.
* The toolchain is the Lemmings Next remake's: Boriel's `zxbasm`, Python 3,
  `make_nex.py`, and a Python model of the Next for the checks.
* Step 0, a skeleton that builds, loads your game and checks it, is done.
* Step 1, drawing the pictures, is done: all 43 come out byte for byte as
  the PC draws them (visual and priority screens), in 0.2-0.4 seconds each.
* Step 2, the views (the sprites), is done: all 1,121 cels of the 151
  views come out byte for byte as `extract_graphics.py` draws them,
  mirrored ones included, and the viewer animates them.
* Step 3, the interpreter core, is under way. The title, the age quiz and
  walking the first streets run in lockstep with the real interpreter
  (742 cycles of the quiz, and room 11 with Larry walking, match the PC's
  variables, flags, objects and picture buffer after every cycle). In the
  model a cycle of Larry walking takes about 50 ms at 28 MHz, screen
  update included; the game's normal speed is a cycle every 100 ms.
* One display mode, EGA, and one sound, the Tandy version on the AY chip:
  the best of each for the Next.

## 1. The toolchain

| Tool | What | Where |
|---|---|---|
| `zxbasm` (Boriel's ZX Basic, `pip3 install zxbasic`) | assembles the Z80 | `Engine/build.sh` |
| `make_nex.py` | packs the program into `LSL1.NEX` | `Engine/tools/` |
| `lslconv.py` (Python 3.8+, no extras) | your PC files to `LSL1/RES.BIN` and `INDEX.BIN` | `Converter/` |
| `run_nex.py` (needs `pip3 install z80 pillow`) | runs `LSL1.NEX` on a model of the Next and checks it; takes screenshots | `Engine/test/` |

This is the same set Brett used for the Lemmings Next remake, and the model
of the Next is that project's, cut down to what this one uses so far.
`lslconv` reuses `Original_IBM/tools/agi_resources.py` to read the VOL files,
so there is one reader for the whole project.

Build and test:

```
cd LSL1/Remake_Spectrum_Next/Converter
python3 lslconv.py                  # reads ../../Original_IBM/Game_Files/Game
cd ../Engine
./build.sh                          # build/LSL1.NEX, copied into build/sd/LSL1
python3 test/run_nex.py             # the checks and build/shots/step0.png
```

Then copy `Engine/build/sd/LSL1` to the top of the SD card and run
`/LSL1/LSL1.NEX` from the browser.

## 2. Why an interpreter

Brett chose this for both remakes on 2026-12-11. LSL1's rules are not
machine code. They are 46 bytecode scripts (165K) that Sierra's interpreter
runs, with 174 commands and 19 tests. So "porting the logic" means porting
the interpreter: we write it in Z80, command by command, from the PC's own
code (the command tables are at DS:061D and DS:08F5 in AGIDATA.OVL), and it
runs the bytecode from your files. Every room, puzzle, message and joke
comes from your copy, exactly as Al Lowe wrote it, and none of it goes into
the repo.

The decompiler and `gameplay.md` tell us what the scripts expect and let us
test the interpreter one command at a time. The desktop remake
(`../Remake_SDL3`) is the same design in C, so it is a handy second
reference: when the Z80 and the C give the same screen, and both match the
original, we can be confident.

## 3. The display

The PC's EGA screen is 320x200: a status line, the picture (160x168, each
pixel two dots wide) and the input line, in 25 lines of 8x8 letters.

| Next mode | Fits? |
|---|---|
| ULA or Layer 2 256x192 | No: 320 dots don't fit in 256, and halving the width spoils the art |
| **Layer 2 320x256, 8 bits a dot** | **Yes: 320x200 fits with 28 rows above and below. 80K.** |
| Layer 2 640x256, 4 bits a dot | Fits too, same 80K, but each game pixel is 4 dots; no gain |
| Tilemap | No: AGI draws freely, not in tiles |

So Layer 2 at 320x256, palette entries 0-15 set to the EGA colours (each
EGA level 00h/55h/AAh/FFh becomes the Next's 0/2/5/7 out of 7). The rest of
the palette is free.

**One display mode: EGA.** Brett chose the best-looking mode for the Next
(2026-12-11). EGA shows all 16 colours of the art, and the VGA and Tandy
versions of the 1987 game look the same. CGA (4 colours, dithered) and
Hercules (mono, and 336 rows, more than Layer 2's 256) would only look
worse, so the Next has no mode switch.

**Sprites are drawn in software**, as the PC did. AGI hides parts of each
moving object behind the scenery using the *priority screen*, pixel by
pixel, and saves the background under each object. Hardware sprites can't
do per-pixel priority against a picture, so they'd only cause differences.

Layer 2 at 320x256 stores the screen a column at a time (256 bytes per
column, 32 columns per 8K page). That suits AGI well: each game pixel is two
dot columns in the same page, and going down a column is just `inc l`.

**Letters**: the PC used the IBM ROM font, which isn't in the game files.
The Next uses the same letters: `lslconv` reads letters 0-127 of the IBM
EGA ROM's 8x8 set from `Original_IBM/ibm-ega__8x8.bin` (Brett put it there
and is happy for it to be in the repo for this project) into `RES.BIN`.
Without it, the Next ROM's letters stand in. *(To check: whether AGI 2.917
draws its own letters or calls the BIOS.)*

## 4. Memory and banking

Everything is in 8K pages. An unexpanded Next has pages 0-95.

| Pages | What |
|---|---|
| 4, 5, 0 | the program at 8000h-DFFFh (the interrupt vectors at DF00h, the stack below them; the program may reach DE00h) |
| 10-11, 14-15 | banks 5 and 7, left alone (esxDOS and NextZXOS) |
| 16 | `INDEX.BIN` |
| 18-27 | Layer 2 (320x256, bank 9) |
| 28-31 | the AGI screen buffer (160x168, a byte a pixel, visual colour in the low 4 bits and priority in the high 4, as the PC kept it), then the interpreter's state at 6900h-7FFFh: variables, flags, objects, strings, messages |
| 32 | the flood fill's seeds (mapped in while a picture is drawn) |
| 33, 17, 12, 13 | what's under the drawn objects (saved to put back as they move) |
| 34-90 | `RES.BIN`: the whole game, with `AGIDATA.OVL` (57 pages) |
| 6 | an overlay: the menus, the inventory screen and get.string (`src/ov_menu.asm`) |
| 7 | an overlay: saving and restoring games (`src/ov_save.asm`) |
| 9 | an overlay: Sierra's trace window, the PC's Scroll Lock (`src/ov_debug.asm`) |
| 8 | its data: the PC's DS:0000-05E2 image, the script (what was loaded and drawn this room), and the blocks of a save file on their way to and from the SD card |
| 92-95 | the screen buffer kept while show.obj shows an item |
| 1-3, 91 | free: more overlays |

The Z80 sees 64K as eight 8K **slots**. While the game runs:

| Slot | Address | What |
|---|---|---|
| 0-3 | 0000h | the screen buffer (26,880 bytes) and the interpreter's state (256 variables, 256 flags, 20 objects, strings, messages). The 48K ROM and bank 5 go back in only during SD card calls |
| 4-6 | 8000h | the program and the stack |
| 7 | E000h | a window: the resource being read (a picture, a logic, a view: read a byte at a time, moving on to the next page as it goes), or Layer 2 |

The screen buffer is in plain sight all the time, which keeps drawing
simple and quick. The program outgrew slots 4-6, so code that isn't needed every cycle
(the menus, the inventory screen, saving and restoring, the trace window) lives in **overlays**:
pages of their own switched into slot 0 while they run, in place of the
screen buffer's first page (`src/ovl.asm`). They can call anything in the
program; what reads the buffer puts its page back for a moment, and what
draws into it is called through `ov_res_call`, which does the same. One
overlay can call another (restore turns all the menu items back on).
SD card calls from an overlay go through `esx_call` (`src/sys.asm`), which
puts the ROM and bank 5 in slots 0-3 for the call and the overlay and
buffer back after; the file data is in page 8 at E000h.

Keeping the whole game in memory costs 56 pages and saves all the PC's
loading and unloading. The scripts' `load.*` and `discard.*` commands become
bookkeeping only.

## 5. How AGI maps to the Next

| PC (AGI 2.917) | Next |
|---|---|
| The cycle: logic 0 runs, objects move, the screen updates, about 20 cycles a second at normal speed (v10 sets the delay) | The same loop, timed by the CTC timer interrupt as in Lemmings (so 50 Hz and 60 Hz Nexts run at the same speed). *(To check: the PC's exact clock in the interpreter.)* |
| Logic bytecode: 174 actions, 19 tests, `if`/`goto` | A Z80 dispatcher with the same two tables; the resource window gives the bytecode pointer |
| Pictures: vector commands drawn into the visual and priority screens | A port of the PC's picture routines into the screen buffer, then copied to Layer 2 with each pixel doubled |
| Views and animated objects: loops, cels, motion, priority, control lines, collisions | A port of the PC's object routines; software drawing with priority, background save and restore, and only the changed areas copied to Layer 2 |
| Text: message windows, status line, input line, menus | The same layout on the 40x25 text grid |
| Parser: WORDS.TOK synonym groups, `said()` | Same, reading WORDS.TOK from `RES.BIN` |
| Sound: PCjr/Tandy note lists, 3 tone voices and noise | The Tandy sound on the AY (see below) |
| Keyboard: arrows to walk, typing, Esc for menus, function keys | Next keyboard and cursor keys, joystick to walk. The function keys are **Inv Video then a number**: Inv Video (Caps Shift + 4) and then 1-9 for F1-F9, 0 for F10, as Brett's Locomotive BASIC conversion does. Brett asked (2026-12-12) for the PC's Alt and Ctrl keys: **Symbol Shift + Z, X, V, D, E, I, M, P** are the eight Alt keys LSL1 uses (those letters lose their symbols), and **Graph (Caps Shift + 9), then a letter** is Ctrl and that letter. The NMI button is left alone: the QL core uses NMI + number, but it gave trouble on the Locomotive conversion |
| Save and restore to disk | esxDOS writes the save to the SD card |

### Sound

Brett chose the **Tandy / PCjr** sound for the Next (2026-12-11): all three
tone voices and the noise voice on the AY, which has 3 tone channels and a
noise generator of its own. There is no PC speaker mode on the Next.

The sounds stay in the game's own format in `RES.BIN`. `src/sound.asm`
is a port of the PC's player, routine by routine (AGI 7ECFh start, 7F55h
the 60 Hz tick, 7FFAh stop, 802Ch note out, 809Bh volume out, the volume
envelope at DS:17AE, v23 and the Tandy's "+2 when loud" quirk). It makes
exactly the bytes the PC sends to the Tandy's chip (port C0h) and hands
each to `chip_out`, which keeps the chip's registers and sets the AYs to
match:

* TurboSound (NextReg 08h bit 1), all AYs mono (NextReg 09h bits 5-7), as
  the Tandy had one speaker. AY 1's tones A, B, C play voices 0-2, AY 2's
  channel A the noise. They are set up at the start (`s_sound` in
  `src/ov_save.asm`, the start-up overlay).
* Tone: the Tandy's chip runs at 3.579545 MHz and divides by 32, the AY at
  1.75 MHz by 16, so the AY period is the divider * 0.978
  (divider - divider * 23 / 1024; a divider of 0 is 1024).
* Noise: white noise on the AY's noise generator (period = the shift rate's
  divider of 16, 32, 64 or voice 2's, * 0.978, at most 31); the Tandy's
  "periodic" noise as a tone 16 times lower.
* Volume: the chip's 2 dB steps to the AY's nearest level
  (15, 14, 13, 11, 10, 10, 9, 8, 8, 7, 6, 6, 5, 4, 4, off).

The Next runs as machine type 2, a Tandy (`start_machine` in `agi.asm`),
as the PC interpreter's `-t` does. So the game also sets up the Tandy's
keys: the number keys walk Larry and + and - set the volume. Type 0 (a
PC) is kept for the checks: then only voice 0 counts and nothing plays.

The 60 Hz ticks come from an interrupt, as the PC's did from its timer
(Brett heard the music slow down during play when they came from the main
loop, 2026-12-12). CTC channel 0 interrupts about 1709 times a second
(hardware IM2, the vectors at DF00h); each period adds its length in
65536ths of a 60 Hz tick, by the video timing (NextReg 11h), and channel 1
counts the periods so a late interrupt loses none (the Lemmings remake's
timer). Each tick plays the sound (`sound_tick60`) at once and adds one to
`irq_ticks`; `host_wait` hands those ticks to the game (the clock, the keys,
the cycle's wait), so a slow cycle catches up as on the PC. Not while
esxDOS has slots 0-3 (`in_esx`). The checks' model has no interrupts
(`irq_allow` 0: the ticks come from `host_wait` as before), but
`run_nex.py`'s `irq_hz` can run `irq_tick` 60 times a model second at
whatever point the program is at.

## 6. How we check it

As in Lemmings: decide how to verify before writing much code.

* **Pictures** (done): `extract_graphics.py` draws every picture
  pixel-exact against the real interpreter in DOSBox. The Next's picture
  code, run in the model, gives the same visual and priority screens for
  all 43 pictures, byte for byte. LSL1's pictures never use the pen, so 32
  made-up pictures check the pen too: every size, circle and square, solid
  and splattered.
* **Views** (done): every cel of every loop of every view, against
  `extract_graphics.py`'s cels, byte for byte. Drawing with priority (an
  object hidden behind the scenery) comes with the animated objects in
  step 4.
* **Logic** (`test/lockstep.py`): the real interpreter runs headless
  under `Original_IBM/tools/agisim.py` (Unicorn) with a key script and
  records each cycle. The Next's program then runs on the model with the
  same keys and the same timer ticks: wherever it waits for time or a key
  (`host.asm`), the check stops it and does what the PC did. After every
  cycle it compares all the variables (bar the clock), flags, objects and
  the picture buffer. The desktop remake is checked the same way.
  With `--sound` it also compares every byte both send to the Tandy's
  sound chip and the tick it went, and checks the AYs follow them.
* **Brett on real hardware** for speed, colours, sound and feel.

## 7. Steps

| Step | What you'll see |
|---|---|
| 0 | **Done.** The Next sets up the screen, loads your game, checks it and lists what it found |
| 1 | **Done.** The pictures: a viewer that draws all 43 room pictures (and their priority screens) from your files. Since 2026-12-12 it is a program of its own, `LSL1VIEW.NEX` (`src/viewer.asm`: `main.asm` built with `VIEWER` defined), so the game has room to grow |
| 2 | **Done.** The views: animate every view's loops and cels |
| 3 | **Done.** The interpreter core: variables, flags, the logic dispatcher, text windows; the title and the age quiz run |
| 4 | **Done.** Animated objects, walking, priority and room changes: walk Larry round the game |
| 5 | **Done.** The parser, inventory, menus, save and restore (the PC's file format: checked byte for byte against the real interpreter, and restoring either side's saves keeps step with it): the game is playable |
| 6 | **Done.** The Tandy sound on the AY: every byte for the chip checked against the real interpreter's, tick by tick. Since 2026-12-12 the debug commands too (obj.status.v, show.mem, show.pri.screen: Alt-E, I, M, P in Sierra's debug mode), and a remake credit box after version() (`remake_credit`, off in `test/lockstep.py`) |
| 7 | **Done** (2026-12-12). Whole-game check: `test/playthrough.sh` plays the game from start to the ending in lockstep with the real interpreter, about 30,000 cycles, all matching, sound included. It found one bug (parse() has to reset f2 and f4 first: the liquor store's phone call parses twice in one cycle). Brett's hardware testing found another: after a room loaded, the timer ticks owed were handed over one at a time, so animations ran fast for a moment (now all at once, as the PC's timer counted them). Real-hardware polish goes on as Brett tests |
| 7a | **Done** (2026-12-12, Brett asked). Sierra's trace window (the PC's Scroll Lock, here Caps Shift + 2): `src/ov_debug.asm`, overlay page 9, a port of AGI 8BCAh-8FCFh. Checked against the emulated PC (the same lines, + included) and DOSBox (the box and text pixel for pixel) |

## 8. Questions for Brett

* None open right now. (Decided 2026-12-11: EGA only, Tandy sound only,
  function keys as Inv Video then a number.)
