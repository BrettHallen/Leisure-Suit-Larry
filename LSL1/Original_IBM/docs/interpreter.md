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
