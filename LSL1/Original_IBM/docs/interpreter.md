# The AGI v2.917 interpreter: notes for the remake

## TL;DR

* `tools/agisim.py` runs the real interpreter from your own game folder on an
  emulated 8086 (Unicorn), with no screen. It is the reference the desktop
  remake is checked against, cycle by cycle.
* Run `python3 agisim.py --selftest` to check it works (needs
  `pip install unicorn`). It boots, shows the title, and reaches the age check.
* This page lists what is known about where the interpreter keeps things and
  how it keeps time. Code addresses are offsets in the AGI code segment; the
  AGI file offset is 200h more. `DS:` addresses are in AGIDATA.OVL.

## Using agisim.py

```
cd LSL1/Original_IBM/tools
python3 agisim.py --selftest
python3 agisim.py --keys "{wait 100}{enter}{wait 10}{enter}" --cycles 50 --dump ../extracted/sim
```

* `--keys` is a key script. Plain characters are typed. `{enter}`, `{esc}`,
  `{f1}`-`{f10}`, `{up}`, `{down}`, `{left}`, `{right}`, `{space}`, `{bs}`,
  `{tab}`, `{alt-a}`-`{alt-z}` press keys. `{wait N}` runs up to N cycles
  and stops early when the game is waiting for a key. `{cycles N}` runs
  exactly N cycles.
* `--dump DIR` writes `state.jsonl`, `picture.bin` (the 160x168 buffer at
  the end) and `screen.txt` (the text on screen). Each line of
  `state.jsonl` is the state at the start of one cycle: room, variables,
  flags and the raw animated object table (as hex), the clock, a CRC of the
  picture buffer, and the keys and BIOS time reads that came in since the
  line before (a key also says whether it came while the game waited for a
  key, and at which timer tick). The last line, marked `"final"`, is where
  the run stopped, in the middle of a cycle. The remake's
  `test/lockstep.py` uses all this to replay the same run in the port.
* `--args` passes switches to the interpreter (`-e` EGA is the default).
* From Python: `AgiSim(game)`, then `run(cycles=n)`, `play(script)`,
  `vars()`, `flags()`, `objects()`, `picture_buffer()`, `screen_text()`,
  `poke_var()`, `poke_flag()`.

## How it starts

1. `LL.COM` (the loader, `SIERRA.COM` renamed) reads `AGI` into memory,
   decrypts it with the 128-byte key at CS:0141, makes a new PSP (int 21h,
   26h) and jumps to it.
2. The interpreter loads `AGIDATA.OVL` as its data segment, picks a display
   driver (`EGA_GRAF.OVL` with `-e`) and the sprite overlay (`IBM_OBJS.OVL`),
   then reads LOGDIR, PICDIR, VIEWDIR, SNDDIR, WORDS.TOK and OBJECT, and opens
   the VOL files.
3. It installs its own handlers for int 8 (timer), 9 (keyboard), 1Ch, 23h,
   24h and 1Fh (the font for characters 128-255).

## Time

* The interpreter sets the PC timer to 60 Hz (divisor 4DAEh). Its int 8
  handler (845Ah) runs the sound, and passes every third tick on to the BIOS,
  so the BIOS clock and int 1Ch run at 20 Hz.
* The int 1Ch handler (8485h) calls the clock routine (7E35h). It counts
  twentieths of a second in DS:177A and keeps the game clock in v11
  (seconds), v12 (minutes), v13 (hours) and v14 (days).
* **One game cycle** starts with the routine at 7EB1h. It waits until DS:177A
  reaches v10 (the speed; 2 = normal = 10 cycles a second), then sets it
  back to 0.
* The keyboard is read by the timer too: every 20 Hz tick (449Ah) takes the
  keys out of the BIOS buffer and puts them in the interpreter's event
  queue (DS:11B2, 20 entries; DS:1202 write, DS:1204 read). So a key only
  reaches the game after a tick.
* `agisim.py` acts like an infinitely fast PC: loading and drawing take no
  time. Timer ticks come only while the interpreter waits: in the cycle wait
  (until DS:177A reaches v10, and at least one 60 Hz tick per cycle so keys
  come in even at speed 0), and in the loops that wait for a key (4620h
  after a message, 45DCh in the line editor, 1D71h in a message with a time
  limit) when the event queue is empty. Runs repeat exactly, and the remake
  does the same, so the two can be compared cycle by cycle.

## Where the state is

| What | Where |
|---|---|
| Variables v0-v255 | DS:0009, one byte each |
| Flags f0-f255 | DS:0109, 32 bytes; bit 7 of the first byte is f0 |
| Animated objects | from the word at DS:0963 to the word at DS:0965, 2Bh bytes each |
| Picture buffer | 160x168 bytes at segment [DS:1365]; colour in the low nibble, priority in the high nibble; sprites are drawn into it too |
| Display type | DS:1128 (0 CGA composite, 1 CGA RGB, 2 Hercules, 3 EGA, 4 VGA) |
| Machine type | DS:1126 (0 PC, 1 PCjr, 2 Tandy, 8 PS/2 model 30); 0 and 8 play sound on the PC speaker (first voice only), the others on the 3-voice chip |
| Event queue | DS:11B2-1201, 4 bytes each (type, value): 1 key, 2 direction, 3 controller |
| Logic messages | encrypted with "Avis Durgan" (DS:08E9) |

Checked in the emulator (`--selftest`): after set-up v90 (money) is 94 and v7
(max score) is 222, as logic 51 sets them. At the title, the priority screen
is exactly picture 1 as `extract_graphics.py` draws it, and the visual screen
differs only where the "Leisure Suit Larry in" lettering sits.

## Text

Text goes through the routine at 29F6h (one character at the BIOS cursor). It
uses int 10h to move the cursor and to write the character. Inverse text is
drawn by building the glyph as character 80h through the int 1Fh font. The
EGA and CGA glyphs come from the PC's ROM font (F000:FA6E), which is not in
the game files. `agisim.py` keeps a 40x25 text copy by watching 29F6h. It
doesn't see a message box being removed, so old text can stay in the copy.

## Keyboard

The int 9 handler (5F6Eh) looks at port 60h for a few special keys (keypad 5,
Ctrl+arrows) and passes everything on to the BIOS. The game reads keys with
int 16h, from the timer (see Time). `agisim.py` puts keys in through port
60h and int 9, one at a time: at the start of a cycle, or, while the game
waits for a key, in place of a timer tick.

## Tables in AGIDATA.OVL

AGIDATA.OVL is exactly 8K, and it is the interpreter's data segment: offset
xxxx in the file is DS:xxxx. (The Spectrum Next remake keeps it in a page of
its own for that reason.) Besides the state above, it holds tables the
interpreter reads all the time. Both remakes read these from the owner's
file instead of copying them.

| What | Where |
|---|---|
| Arrow keys to directions | DS:16A9: pairs of words (BIOS key, direction), a 0 key ends it. 4800h up 1, 4900h 2, 4D00h right 3, 5100h 4, 5000h down 5, 4F00h 6, 4B00h left 7, 4700h 8 |
| Number keys to directions (Tandy only, AGI 46E8h) | DS:16CD: the same, for '8' 1, '9' 2, '6' 3, '3' 4, '2' 5, '1' 6, '4' 7, '7' 8, '5' 0 (stop) |
| A step in each direction (0-8) | DS:0A59: x, words (0, 0, 1, 1, 1, 0, -1, -1, -1); DS:0A6B: y (0, -1, -1, 0, 1, 1, 1, 0, -1) |
| The direction to a place (AGI 16EDh) | DS:0A7D: 3x3 words, row by y (above, level, below), column by x (left, level, right): 8 1 2 / 7 0 3 / 6 5 4 |
| Loop for each direction | DS:08D5: views with 2 or 3 loops (4 4 0 0 0 4 1 1 1); DS:08DF: views with 4 loops (4 3 0 0 0 2 1 1 1). 4 means "leave the loop as it is" |
| Each action's handler, argument count and which arguments are variables | DS:061D, 4 bytes each (174 actions) |
| Each test's handler and argument count | DS:08F5, 4 bytes each (19 tests) |
| The escape character in messages | DS:0D0D: a backslash, set to '@' while the save and restore screens are up |
| The interpreter's own messages | DS:05E3 "Press ENTER to quit...", DS:0AA3 the version, DS:0AD3 "Press ENTER to restart...", DS:0C05 "Game paused...", DS:0F77 "Score:%d of %d  ", DS:0F88 "Sound:%s" |
| Priority of each picture row | DS:1270, built at AGI 55DAh: rows 0-47 are priority 4, then 12 rows each for 5 to 14 |

## Found while building the desktop remake

* **Speed 0.** The cycle wait (7EB1h) waits at least one 60 Hz tick per
  cycle, so even at speed 0 the game runs at most 60 cycles a second and
  keys still come in.
* **Machine type** (DS:1126) changes more than sound. Switches: `-p` gives
  0 (PC), `-t` 2 (Tandy), `-s` 8 (PS/2). v20 is the computer type and v22
  the sound type (1 on a PC, 3 otherwise). On a Tandy the number keys move
  ego too (46E8h, table DS:16CD: the digit keys '1'-'9' as directions).
  LSL1's logic 51 also maps `=` and `+` (c38) and `-` (c39) on a Tandy, and
  logic 0 turns them into sound volume changes (v23). The CGA colour
  mapping of text and views (77AAh, 5857h) only happens on machine 0.
* **Sound timing** (7ECFh start, 7F55h tick from the 60 Hz timer, 7FFAh
  stop, 809Bh voice out). The game waits on the flag a sound sets when it
  ends, so the end time matters. On machine 0 and 8 only voice 0 plays and
  counts. The whole player is in [sound.md](sound.md).
* **add.to.pic** (2D52h) builds the cel in an object record of its own
  (DS:0EAC), cleared first, so its number is 0. It is placed like a
  normal object (fix position) before it is drawn into the picture.
* **Sprites over control lines** keep the control (priority 0-2) nibble of
  the picture.
* **new.room** (1792h) stops the sound, forgets objects, flushes keys,
  resets the script and forgets every logic but logic 0. Then the trace
  logic is loaded without being recorded (182Bh).
* **show.obj** (5E13h) turns script recording off while it shows the view.
* **toggle.monitor** (7885h, LSL1's Ctrl-R "Graphics Mode"): only on
  machine 0, outside room 0, and with CGA (display type 0 or 1). It builds
  the logic table (1364h), flips DS:1128 between 0 and 1, clears the
  picture (5460h) and redraws everything as restoring does (6755h). v26 is
  not changed.
* Saved games: see [save-format.md](save-format.md). Text, boxes and input
  on each display: see [game-screen.md](game-screen.md).

### agisim.py additions

* `--args -h` runs the Hercules driver (agisim flips port 3BAh bit 7 so the
  driver's card check passes).
* `--dump` also writes `vram.bin` (the screen: 32 KB from segment [DS:1367]
  on Hercules, else 16 KB at B800h) and `hercbuf.bin`. The final record says
  whether the game was waiting for a key.
* `--dump` also writes `sound.txt`: every write to the sound ports (C0h,
  42h, 43h, 61h) with its timer tick.
* `--save-dir DIR` is where the game's saves go (drive C:, directory
  \SIERRA; `--cwd=` makes the current directory C:\ instead, as both
  remakes do). int 21h 4Eh and 57h are handled.
* The menu and inventory event wait (453Eh) counts as a key wait, like
  4620h, 45DCh and 1D71h.
* Key scripts can press Scroll Lock with `{scroll}`: int 16h ah=2 then
  returns it in bit 10h, and it goes in state.jsonl as key -1. The trace
  window's key wait (8E2Bh) counts as a key wait (see debug-mode.md).
* have.key's event read (09C5h) counts as a key wait too, but only from the
  second read in a cycle on (see have.key below). The desktop remake does
  the same in its have.key.

## Found while building the Spectrum Next remake: the debug commands

LSL1's debug mode (Alt-D, logic 0 sets f32 and loads logic 52) uses three
commands no other part of the game does. Read from the decrypted
interpreter (code offsets, as above):

* **obj.status.v** (action 85h, 71EEh, one variable). It formats DS:1709,
  `"Object %d:\nx: %d  xsize: %d\ny: %d  ysize: %d\npri: %d\nstepsize: %d"`,
  with sprintf (2374h): the object's number, then its words x (+3), xsize
  (+1Ah), y (+5), ysize (+1Ch) and its bytes priority (+24h) and step size
  (+1Eh). Then it prints it in a message box (1CE8h). No range check: logic
  52 keeps the number to 15. Alt-E shows object 0, Alt-I asks for one.
* **show.mem** (action 87h, 14BDh). Formats DS:0A11, `"heapsize: %u\nnow:
  %u  max: %u\nrm.0, etc.: %u\nmax script: %d"`, as a box. The figures are
  the heap's, each less its base DS:0A4F: heapsize from DS:0A53, now
  DS:0A4D (the top, moved by the allocator at 13D0h), max DS:0A57 (the
  highest top, kept by the allocator), rm.0 DS:0A51 (the top once room 0's
  set-up is done; new.room goes back to it). "max script" is DS:1705, the
  most script entries there have been (set at 7061h when an entry is
  added; never reset). In agisim (640K) a game in room 11 shows heapsize
  57744, now 51666, rm.0 22891, max script 32. The heap holds each
  resource plus a small record (logic 52, 867 bytes, takes 877).
* **show.pri.screen** (action 1Dh, 7254h). Sets DS:174B, calls 547Eh,
  waits for Enter or Esc (4618h), calls 547Eh again and clears DS:174B.
  With DS:174B set, 547Eh rotates every byte of the 160x168 buffer by four
  bits (the priority and colour nibbles swap places), then shows the
  picture area. So the first call shows the priority screen and the second
  swaps the buffer back. The status line and input line stay as they were.
* **version** (action 8Dh, 7275h) prints DS:0AA3, `"Adventure Game
  Interpreter\n      Version 2.917"`, in a message box. Both Alt-V and
  turning debug mode on print the game's credits first, then call it.
* Actions A3h and A4h (3939h, 394Bh) only set DS:0D07 to 1 or 0. AAh
  (2726h) and ADh (5F67h) are the others LSL1 never uses.

## Found while building the Spectrum Next remake: have.key loops, the boss key

* **have.key** (test 0Dh, 09BEh) loops inside itself only past events that
  aren't keys (459Eh returns FFFFh); with no event at all it is false. The
  help screens (logic 55, F1) wait with `if (!have.key()) goto` loops in
  the logic, so the game stays in one cycle while the keyboard interrupt
  (int 9) puts the next key in the event queue. The timer keeps running
  in that loop. A port that takes keys only between cycles hangs here.
  agisim.py does too, as it gives the timer and keys only at its wait
  points: adding 09C5h to CODE_WAIT_POLLS, for a second have.key in the
  same cycle, lets it run. The shared agisim.py now does this.
* **The boss key** (Ctrl-B, c41, logic 0 does new.room(20)): logic 20
  draws a random chart picture (20, 29 or 30), turns off the menus and
  input, and on any key prints "Sorry, but you'll have to restore your
  game; when you panic, I forget everything!" and calls restore.game. With
  no saved games that only says there are none, and it starts over. The
  controllers in logic 0's f109 block still work there: F9 (restart) and
  Alt-Z (quit) get you out.
* **quit(0)** (027Fh) asks DS:05E3, "Press ENTER to quit.\nPress ESC to
  keep playing.", and on Enter the interpreter goes back to DOS.

## Found while building the Spectrum Next remake: the whole-game check

* **parse** (action 75h, 1958h) first resets f2 (input received) and f4
  (input parsed), then parses the string only if its number is under 12
  (18ACh). f2 is set again only if a known word was found. The liquor
  store phone call (logic 22, 555-8039) does get.string and parse twice
  in the same cycle ("what do you want to buy?", then "where do you want
  it delivered?"): the first said() that matches sets f4, so without the
  reset the second answer is never understood.
* **Debug mode costs memory.** While f32 (debug) is set, logic 0 loads
  logics 52 and 53 again after every new.room. At the blackjack table
  (room 38) the first deal then stops with "No memory. Want 1476, have
  1326" (in agisim), and Enter goes back to DOS. The heap is the rest of
  the data segment, so it doesn't depend on how much memory the PC has.
  With debug mode off the game deals fine.
* **f48 holds the room.** Logic 0 skips new.room.v(v76) while f48 is set
  (it zeroes v76 instead); debug mode shows an "H" at the end of the
  status line then. Scenes set it, for example the blackjack table until
  you stand up, and Fawn's dance.
* **The cycle wait after a long load.** The timer interrupt counts the
  cycle's ticks (DS:177A) in real time, even while a room loads and draws.
  So after a slow room change the next cycle starts at once and the count
  goes back to 0: only one cycle comes early, then the speed is normal.
