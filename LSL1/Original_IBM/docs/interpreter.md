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
  `{tab}` press keys. `{wait N}` runs up to N cycles and stops early when the
  game is waiting for a key. `{cycles N}` runs exactly N cycles.
* `--dump DIR` writes `state.jsonl` (one line per cycle: room, variables,
  flags and the raw animated object table, as hex), `picture.bin` (the
  160x168 buffer at the end) and `screen.txt` (the text on screen).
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
  back to 0. `agisim.py` hooks this routine to count cycles, and gives timer
  ticks only while the interpreter waits there. So every cycle gets exactly
  v10 twentieths of a second, and runs repeat exactly.

## Where the state is

| What | Where |
|---|---|
| Variables v0-v255 | DS:0009, one byte each |
| Flags f0-f255 | DS:0109, 32 bytes; bit 7 of the first byte is f0 |
| Animated objects | from the word at DS:0963 to the word at DS:0965, 2Bh bytes each |
| Picture buffer | 160x168 bytes at segment [DS:1365]; colour in the low nibble, priority in the high nibble; sprites are drawn into it too |
| Display type | DS:1128 (0 CGA composite, 1 CGA RGB, 2 Hercules, 3 EGA, 4 VGA) |
| Sound hardware | DS:1126 (0 = PC speaker) |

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
int 16h. `agisim.py` puts keys in through port 60h and int 9, one at a time.
