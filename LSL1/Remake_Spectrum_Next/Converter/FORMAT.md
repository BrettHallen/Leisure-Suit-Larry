# lslconv's files: the format

## TL;DR

* `lslconv.py` writes a folder called `LSL1` with three files: `RES.BIN`
  (the whole game), `INDEX.BIN` (where everything is in it) and
  `LSLCONV.TXT` (a note of what was read).
* The resources are copied byte for byte from your VOL files. Nothing is
  changed yet. The Next's interpreter reads them as the PC's did.
* Everything is laid out in 8K pages, the Next's unit of memory. The engine
  loads `RES.BIN` straight into pages 34 onwards.
* Format version 2. The engine refuses an `INDEX.BIN` of another version.
  (Version 2 added the pen shapes.)

## RES.BIN

The resources one after another, padded to a whole number of 8K pages.

* Order: logics 0-255, pictures, views, sounds (each in number order, missing
  numbers skipped), then `WORDS.TOK` and `OBJECT` as whole files, then the
  pen shapes.
* The pen shapes are the interpreter's own, from `AGIDATA.OVL`: 8 circles,
  sizes 0-7, each 2n+1 rows of 16 bits (little-endian), 128 bytes in all.
  `lslconv` reads the 8 pointers at DS:160F and checks the bit list at
  DS:15EF first, so it only accepts the v2.917 file it knows.
* The font (if `lslconv` found one): letters 0-127 of the IBM EGA ROM's
  8x8 set (`Original_IBM/ibm-ega__8x8.bin`), 8 bytes a letter, top row
  first, the leftmost dot in bit 7. 1024 bytes.
* No resource runs past the end of the page *after* the one it starts in.
  So the engine can map a resource's first page and the next one into two
  slots in a row (a 16K window) and read all of it. When a resource would
  run further, it starts on a fresh page instead. The largest LSL1 resource
  is a 10,964-byte logic.

## INDEX.BIN

One 8K page.

| Offset | Size | What |
|---|---|---|
| 0 | 7 | `LSL1IDX` |
| 7 | 1 | format version (1) |
| 8 | 1 | how many pages `RES.BIN` is |
| 9 | 1 | how many tables follow (5) |
| 10 | 2 | sum of every byte of `RES.BIN`, mod 65536 (little-endian) |
| 12 | 4 | (zero) |
| 16 | 10 | counts: logics, pictures, views, sounds, files (16-bit words) |
| 100h | 5 x 1280 | five tables of 256 entries, 5 bytes each |

The tables are, in order: logics, pictures, views, sounds, files (0 =
`WORDS.TOK`, 1 = `OBJECT`, 2 = the pen shapes, 3 = the font, which may
be missing). Entry *n* of a table is resource number *n*:

| Byte | What |
|---|---|
| 0 | its page within `RES.BIN` (0 = the first), or FFh if there is no such resource |
| 1-2 | its offset in that page (0-1FFFh) |
| 3-4 | its length in bytes |

## LSLCONV.TXT

Plain text: the game folder read, the size and CRC-32 of each input file,
the counts and how full `RES.BIN` is. Handy when two people compare builds.
