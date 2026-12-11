# LSL1 (1987, AGI v2.917) data file formats

## TL;DR

* The game is a standard Sierra AGI version 2 game. Four small directory files
  (LOGDIR, PICDIR, VIEWDIR, SNDDIR) point into three archive files (VOL.0-2).
* Nothing in the VOL files is compressed. Version 3 games added compression;
  this one never uses it.
* The only "encryption" is an XOR with the 11-letter text `Avis Durgan`. It
  hides the text messages inside each logic and the whole OBJECT file.
  WORDS.TOK uses a different trick: each letter is XORed with 0x7F.
* The interpreter itself (the AGI file) *is* encrypted, by the copy
  protection. That is covered in `tools/patch_loader.py`, not here.
* `tools/agi_resources.py` reads the directories and VOL files. The other
  readers (`agi_words.py`, `agi_object.py`, `agi_logic.py`) build on it.

Counts in this copy: 46 logics, 43 pictures, 151 views, 28 sounds,
1086 words in 336 word groups, 21 inventory items.

## Directory files (LOGDIR, PICDIR, VIEWDIR, SNDDIR)

One 3-byte entry per resource number, starting at number 0.

| Bits | Meaning |
|------|---------|
| top 4 bits of byte 0 | which VOL file (0, 1 or 2) |
| other 20 bits (big-endian) | byte offset inside that VOL file |

`FF FF FF` means "there is no resource with this number". The file is just
long enough for the highest number used, so LOGDIR is 177 bytes (59 slots,
46 in use).

## VOL files

Resources sit back to back. Each one has a 5-byte header:

| Offset | Size | Meaning |
|--------|------|---------|
| 0 | 2 | signature `12 34` |
| 2 | 1 | VOL number again (a sanity check) |
| 3 | 2 | payload length, little-endian |
| 5 | n | payload |

The disk number in the header lets the interpreter spot a wrong floppy.
The 1987 release ships on two disks, which is why there are three VOL files.

## LOGIC resources (the game scripts)

```
+0   2 bytes   bytecode length L (little-endian)
+2   L bytes   bytecode
+2+L           message block
```

The message block:

```
1 byte     number of messages N
2 bytes    pointer to the end of the text
N x 2      pointer to message 1, 2, ... N (0 = unused number)
...        the text, zero-terminated strings, XOR "Avis Durgan"
```

Pointers count from the byte just after N. The XOR key restarts at the first
byte after the pointer table and runs on through all the text.

### Bytecode

| Byte | Meaning |
|------|---------|
| `00` | return: stop running this logic for this cycle |
| `01`-`AD` | an action command; its arguments follow, one byte each |
| `FF` | start of an "if"; conditions follow until the next `FF` |
| `FE lo hi` | goto; signed offset from the end of this instruction |

Inside an if's condition list:

| Byte | Meaning |
|------|---------|
| `00`-`12` | a test command, arguments follow |
| `FD` | "not": flips the next test |
| `FC` | opens, and later closes, an "or" group |
| `FF` | end of conditions, then a 2-byte length of the "then" block |

`said` (test `0E`) is the only command with a variable number of arguments: a
count byte, then that many 16-bit word group numbers.

There is no "else" byte. Sierra's compiler wrote an else as a goto at the end
of the "then" block that jumps over the else part. The decompiler turns that
back into `else`, but only when the jump lands on a clean statement
boundary. A few logics use real gotos (loops in the card games, and one jump
into the middle of a block in logic 45); those stay as `goto Label`.

### The command set and how it was checked

The interpreter keeps two tables in AGIDATA.OVL:

* actions at DS:061D, 174 entries (`00`-`AD`)
* tests at DS:08F5, 19 entries (`00`-`12`)

Each entry is 4 bytes: handler address, number of arguments, and a bitmask
saying which arguments are variables (bit 7 = first argument). The tools use
community names for the commands (`tools/agi_commands.py`), and
`python3 agi_logic.py --verify` checks every argument count against the
table in your copy of AGIDATA.OVL. All 193 match.

Three entries in Sierra's own masks look wrong (put, put.v and show.obj.v).
The masks are only used by the built-in trace window, so it never mattered.

Arguments are always one byte. That is why there are exactly 256 variables
(v0-v255), 256 flags (f0-f255) and so on. Variables are unsigned bytes too, so
money, scores and timers all live in 0-255.

## OBJECT (inventory items)

XOR the whole file with `Avis Durgan` first. Then:

| Offset | Size | Meaning |
|--------|------|---------|
| 0 | 2 | offset of the name area (counted from byte 3) = 3 x item count |
| 2 | 1 | how many animated objects to allocate (16 here) |
| 3 | 3 x n | per item: 2-byte name offset (from byte 3), 1-byte starting room |
| ... | | zero-terminated names |

Room 255 means "the player is carrying it". Item 0 is a "?" placeholder.

## WORDS.TOK (parser dictionary)

| Part | Format |
|------|--------|
| index | 26 big-endian 16-bit offsets, one per letter A-Z |
| words | sorted list, see below |

Each word entry:

* 1 byte: how many letters to reuse from the start of the previous word
* the remaining letters, each XOR 0x7F, with bit 7 set on the last one
* 2 bytes big-endian: the word group number

Words with the same group number are synonyms; the scripts only ever see
the group. Special groups: 0 is filler that the parser throws away (articles
and adjectives), 1 is "anyword", 9999 is "rest of line". Multi-word entries
exist (for example phrasal verbs), and the parser matches the longest one.

## Where to look next

* PICTURE and VIEW formats: [GRAPHICS.md](GRAPHICS.md) and `tools/extract_graphics.py`.
* SOUND: 4-voice PCjr/Tandy note lists. See [sound.md](sound.md).
