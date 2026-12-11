# LSL1 (AGI v2.917) game screen: text, boxes and input on each display

## TL;DR

* [GRAPHICS.md](GRAPHICS.md) says how pictures and views look on each
  card. This page covers the rest of the screen: message boxes, the status
  and input lines, menus and the text screens.
* EGA and CGA put text on a 40x25 grid of 8x8 letters. Hercules uses its
  own 16x12 font (HGC_FONT) and a different row height, and it has no input
  line: typing opens a box instead.
* All of this was found while building the desktop remake, and checked
  dot for dot against the original (DOSBox for CGA, `agisim.py` for
  Hercules).

## Text on EGA and CGA

* Text goes through AGI 29F6h, one character at the BIOS cursor, with int
  10h. In graphics mode the BIOS draws the glyph in the attribute's colour
  on black.
* The attribute (AGI 773Ch): a background other than black gives 8Fh. Bit 7
  makes AGI build an inverted glyph (as character 80h through the int 1Fh
  font), so it reads black on white.
* On CGA (machine type 0 only) the colour becomes one of the mode's four
  (AGI 77AAh): 0,1,1,1,2,2,2,3,3,1,1,1,2,2,2,3 for colours 0-15.
* Clearing (AGI 77E6h): in graphics mode any background but black clears
  to white (attribute FFh). In text mode it is always 0.
* A disabled menu item is grey (AGI 2C37h/2C46h): the glyph is inverted,
  ORed with 55h on even lines and AAh on odd ones, then drawn white on
  black.
* The letters come from the PC's ROM font (F000:FA6E), not the game files.

## Message boxes

* AGI 1D96h formats the message and opens the box. AGI 1F93h does the
  formatting: `%v %m %o %w %s %g` are expanded, and at the width limit the
  line breaks at the last space (DS:0D13), dropping the spaces after it. A
  line with no space breaks right there. The default width is 30.
* At most DS:0D09 lines (20 on EGA/CGA, 24 on Hercules).
* Placement: row = (max rows - 1 - lines) / 2 + 1 + picture row (DS:0D1F),
  column = (40 - width) / 2 (DS:0D21).
* AGI 1E4Bh works out the box in picture pixels (x in 160ths): 10 pixels
  wider and taller than the text, x = col*4 - 5, and its bottom 4 pixels
  below the last text row.
* AGI 54C8h draws it: filled white, then a red frame one pixel in, drawn
  bottom, right, top, left. AGI 5544h puts back what was under it.
* A message with a time limit waits in AGI 1D5Eh (1D71h polls for keys).

## Status line, input line, menus and the inventory

* Status line (AGI 34BDh): "Score:%d of %d" at column 1 and
  "Sound:on "/"Sound:off" at column 30 (strings DS:0F77, DS:0F88).
* configure.screen sets the picture row (DS:05DD), input row (DS:05D5) and
  status row (DS:05DB).
* The input line is drawn by AGI 3652h, the line editor is AGI 0DA9h, and
  the parser is AGI 18ACh (separators DS:0C5F, dropped characters
  DS:0C6D).
* Menus: set.menu 9056h, set.menu.item 9108h, submit.menu 91F3h, the menu
  loop 930Ah, drawing 9490h-95C4h. A highlighted name is white on black
  (9509h), else black on white (955Eh).
* The inventory screen is AGI 31D8h. It switches to the 40x25 text mode
  (7603h) and goes back with 7804h.
* Menus and the inventory wait for events at AGI 453Eh.

## Hercules (HGC_GRAF.OVL)

* The screen is 720x348 dots, one bit each, at the segment in DS:1367
  (32 KB).
* The driver keeps a second buffer of dot patterns at segment
  [DS:1365]+690h: 2 bytes per 2 AGI pixels per line, 2 lines per AGI row.
  It is filled from the picture buffer (97D9h) only when a picture is
  cleared (519Ch), after a picture is drawn or overlaid (63A0h), and around
  show.pri.screen (547Eh converts only when DS:174B is set). show.pic does
  not convert.
* Sprites (HGC_OBJS 9DCFh) write their own patterns. The run's first pixel
  takes the high nibble of the pattern, the next the low one, and so on
  (9E8Eh rotates the pattern for a run starting on an odd column). The
  pattern row is (cel height - row) & 3. Saving and restoring the
  background covers the pattern bytes too.
* Text: the driver hooks int 10h ah=9 and ah=6 (998Ah). Letters are 16x12
  from HGC_FONT (24 bytes each). In each pair of lines the first word goes
  to the lower line. A letter is inverse if attribute & 70h. Grey ORs
  AAAAh.
* Columns start at x = 40 + 16c. Row 0 is lines 0-11. Row r >= 1 starts at
  line 14r - 2 with two blank lines. A clear covers the same lines as a
  cell. Fill FFh is white (attribute 70h gives FFh, 7 gives 0).
* Rows are 7 AGI rows high (DS:0D0B, set at 42D3h), with up to 24 text rows
  (DS:0D09). The picture starts at AGI row 6 (DS:136F) when the picture row
  is 1 or more, else 0 (784Fh).
* Boxes are filled per AGI pixel (4 dots x 2 lines): white for colour 15,
  black for anything else.
* The text screen stays in graphics (97A9h): rows 0-24 are cleared with
  DS:05D1 (attribute 70h gives white).
* No input line. Any key but Enter (AGI 35D2h) opens the ENTER COMMAND box
  (9B92h, text DS:1E24, width 23h). Its loop (9C6Bh) handles keys 0, 3,
  5, 18h and 1Bh. When it ends v19 is 0Dh, and the line goes to 3652h.
* get.string and get.num (0CF3h, 718Fh) open a box as wide as the longest
  answer (4 for get.num). Cancelling the input does nothing if no box is
  open (372Bh).

## How it was checked

* CGA: DOSBox 0.74-3 with `machine=cga`, `LL` (composite) and `LL -r`
  (RGB), screenshots with Ctrl+F5, compared dot for dot with the remake for
  a message box, the status and input lines and a menu.
* Hercules: `agisim.py --args -h --dump DIR` writes `vram.bin` (the 32 KB
  screen) and `hercbuf.bin`. The remake's `test/lockstep.py --display herc
  --screen` compares them with the remake's own screen. Rooms, walking,
  messages, the typing box, menus, inventory, save, restore, restart, the
  age quiz and the title all match dot for dot.
