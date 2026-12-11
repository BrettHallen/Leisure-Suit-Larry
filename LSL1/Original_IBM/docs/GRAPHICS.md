# LSL1 (1987, AGI v2.917) graphics: pictures and views

## TL;DR

* Run `python3 extract_graphics.py` from `tools/`. It reads your own game
  files in `Game_Files/Game` and writes PNGs to `extracted/graphics/`
  (git ignores that folder). Open `extracted/graphics/index.html` to browse.
* There are 43 **pictures** (room backgrounds) and 151 **views** (sprites).
* Pictures are not bitmaps. They are lists of drawing commands (lines, fills,
  brush strokes) that the interpreter replays into two 160x168 screens: the
  **visual** screen you see and the **priority** screen the game uses for depth
  and walls.
* Views are small run-length encoded bitmaps ("cels") grouped into animation
  "loops", usually one loop per direction.
* The tool draws everything as each display driver does: EGA (also VGA and
  Tandy), CGA on an RGB monitor, CGA on a composite monitor, and Hercules.
* Checked against the real 1987 interpreter running in DOSBox: the title
  picture and the four title sprites match pixel for pixel in EGA, CGA RGB and
  Hercules. Composite CGA matches in the patterns written to video memory; its
  colours are an approximation, as they were on real monitors.

## Running it

```
cd LSL1/Original_IBM/tools
python3 extract_graphics.py                    # everything, all modes
python3 extract_graphics.py --pics 11 --views 0 --modes ega,hercules
python3 extract_graphics.py --cels             # also one PNG per cel
```

Options: `--game DIR` (default `../Game_Files/Game`), `--out DIR` (default
`../extracted/graphics`), `--modes` (any of `native, ega, cga_rgb, cga_comp,
hercules`, plus `cga_comp_mono`), `--pics` and `--views` (lists like `1,5-9`).
It needs Python 3.8 or newer and nothing else. It uses `agi_resources.py` to
find resources in the VOL files.

## What comes out

| Folder | Size | What it is |
|---|---|---|
| `pictures/native/picNNN.png` | 160x168 | Visual screen, one PNG pixel per AGI pixel. Best for the remake. |
| `pictures/native/picNNN_priority.png` | 160x168 | Priority screen, in the same 16 colours. |
| `pictures/ega/` | 320x168 | As EGA, VGA and Tandy show it. Each AGI pixel is 2 screen pixels wide. |
| `pictures/cga_rgb/` | 320x168 | CGA with an RGB monitor (`-r` on the command line). 4 colours. |
| `pictures/cga_comp/` | 640x168 | CGA with a composite monitor (the default on CGA). |
| `pictures/hercules/` | 640x336 | Hercules mono. Each AGI pixel is 4x2 dots. |
| `views/<mode>/viewNNN.png` | varies | One sprite sheet per view. One row per loop, cels left to right, transparent background. |
| `views/views.json` | | Where every cel sits on its sheet, its size, transparent colour, and whether it is mirrored. |
| `views/views.txt` | | The same in plain text, plus any view description (inventory items have one). |
| `views/cels/` | | Only with `--cels`: every cel as its own PNG. |

The screen is 200 lines. The picture area is 168 lines. On EGA and CGA it starts
on line 8, under the status line. On Hercules (720x348) it starts at dot 40
across and line 12 down.

## Picture format

A picture is a stream of bytes. Bytes F0 to FF are commands. Anything below F0
is a parameter. A command reads parameters until it meets the next command byte.
Coordinates are X 0-159 and Y 0-167.

| Byte | Command | Parameters |
|---|---|---|
| F0 | Visual colour on | colour (0-15) |
| F1 | Visual off | |
| F2 | Priority colour on | priority (0-15) |
| F3 | Priority off | |
| F4 | Y corner: draw steps, vertical first | x y, then y x y x ... |
| F5 | X corner: draw steps, horizontal first | x y, then x y x y ... |
| F6 | Absolute lines | x y, then x y pairs |
| F7 | Relative lines | x y, then one byte per step: high nibble dx, low nibble dy, each sign + 3 bits |
| F8 | Flood fill | x y pairs |
| F9 | Set pen | one byte: bits 0-2 size, bit 4 square (else circle), bit 5 splatter |
| FA | Plot with pen | (texture byte if splatter), x y, repeated |
| FF | End of picture | |

How the drawing works:

* Both screens start as white (15) visual and red (4) priority. Both "on"
  flags start off.
* A plot writes the visual colour if visual is on, and the priority colour if
  priority is on.
* **Fill** spreads from the given point. If only visual is on, it fills white
  pixels. If only priority is on, it fills priority-4 pixels. If both are on,
  it fills white visual pixels. Filling with white, or with priority 4, does
  nothing.
* **Lines** use the interpreter's own stepping (not Bresenham's exact form),
  so the tool copies it step for step.
* **Pen** shapes are read from your AGIDATA.OVL (the interpreter's data
  segment): 8 circle shapes, sizes 0-7, at DS:160F. Splatter uses an 8-bit
  shift register (shift right, XOR B8h when a 1 falls out) seeded with the
  texture byte OR 1. A dot is drawn when the low two bits are binary 10.
  The brush code is at AGI file offset 6663h.

One thing worth knowing: ScummVM's copy of the pen table differs from the
real one for size 1. The real interpreter draws a 2x3 block there. ScummVM
draws a single row. The tool reads the real table from your file, so it
matches the original.

The priority screen holds more than depth. In AGI, priority values 0 to 3
are "control" lines rather than depth: 0 is a wall nothing can cross, 1 a
barrier only some objects obey, 2 a trigger line, 3 water. Values 4 to 15 are
depth bands. How LSL1 uses them is gameplay detail for the logic work.

## View format

```
byte 0-1   step size and cycle time in early AGI; v2 ignores them
byte 2     number of loops
byte 3-4   offset of a description text, or 0
byte 5..   one 2-byte offset per loop
```

Each loop is a cel count, then one 2-byte offset per cel. Cel offsets count
from the start of the loop. Each cel is:

```
byte 0     width (in AGI pixels; each is 2 screen pixels wide on EGA)
byte 1     height
byte 2     bits 0-3 transparent colour
           bit 7 = mirrored; bits 4-6 = the loop that owns the real data
then rows of run-length bytes: high nibble colour, low nibble count (1-15),
and a 00 byte ends each row. The rest of the row is transparent.
```

A mirrored cel is shared between two loops, usually walking left and right.
When the loop number differs from bits 4-6, the interpreter flips the cel left
to right before drawing it. The sprite sheets show cels as they appear on
screen, so a mirrored loop already looks flipped.

## How each driver shows the graphics

The interpreter always draws into a 160x168 buffer. Each byte holds a colour
in the low nibble and a priority in the high nibble. The display driver
(`*_GRAF.OVL`) then copies that buffer to the screen. The display type lives
in the word at DS:1128: 0 CGA composite, 1 CGA RGB, 2 Hercules, 3 EGA, 4 VGA.
You choose it with `-c`, `-r`, `-h`, `-e` or `-v` on the `SIERRA.COM` command
line, or the interpreter detects it.

### EGA, VGA and Tandy

Each AGI pixel is two screen pixels wide, in the 16 standard EGA colours. The
VGA driver in this version still uses the same 16 colours.

### CGA

On CGA the colour stored in the buffer is already a CGA code, not an EGA
colour. Each code is 4 bits. The table for pictures is at DS:1D2C, 3 bytes per
colour.

* **RGB monitor (`-r`)**. The driver sets background blue and palette 0, so
  the four colours are blue, green, red and brown. Each 4-bit code is two
  screen pixels. Pictures dither: odd rows use the 2nd table byte, even rows
  use the 3rd. Views use a separate table at DS:1D6C. Each view is converted
  once when it loads. The driver marks each cel's transparent colour with code
  4 in a copy of that table, and the change stays for the rest of that view.
  So a later cel with a different transparent colour also loses that colour.
  The tool copies this.
* **Composite monitor (the default)**. The driver uses 640x200 mode with the
  colour burst on. Each 4-bit code becomes 4 dots, which a composite monitor
  shows as one of 16 "artifact" colours. Pictures use the 1st table byte, views
  the table at DS:1D5C. There is no row dither. The tool shows each code as
  one colour, measured from DOSBox's composite emulation. Real monitors
  differed, and colours bled into their neighbours. `--modes cga_comp_mono`
  writes the raw dots instead.

### Hercules

Each AGI pixel becomes 4 dots across and 2 lines down, using a 16 x 8 byte
pattern table at DS:1D9E. Pictures pick the pattern by screen row (row mod 4)
and by column (even columns use the high nibble). Views are drawn by a
different routine (`HGC_OBJS.OVL`), with two quirks. The row phase counts down
from the cel's height instead of using the screen row. Every run of pixels
starts with the high nibble. So a Hercules sprite looks the same wherever it
stands, and can look a little different from the background behind it. The
tool copies both.

## How it was checked

1. The 1987 interpreter was run in DOSBox 0.74 in EGA, CGA (`-r` and default)
   and Hercules modes, and the title screen captured.
2. The title picture (picture 1) from the tool was compared pixel by pixel.
   Every difference is where a sprite or text sits on top.
3. The sprites on the title screen (view 42, the "Leisure Suit Larry in"
   lettering, and view 43, the flying woman) were found in the tool's output
   at exact positions with no wrong pixels, in EGA, CGA RGB and Hercules.
4. 16 test bars in the CGA composite mode gave the composite colours.
5. The driver tables were checked in the disassembled interpreter: brush code
   at AGI 6663h, picture plot at 5431h, CGA conversion in `CGA_GRAF.OVL` at
   0015h and 0037h, Hercules copy in `HGC_GRAF.OVL` at 0099h, Hercules sprites
   in `HGC_OBJS.OVL` at 00DFh. AGI file offsets are code offsets plus 200h.
