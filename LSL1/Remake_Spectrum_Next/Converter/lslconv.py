#!/usr/bin/env python3
"""
Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen
Original game by Al Lowe (Sierra On-Line)

lslconv.py: turns your own copy of the PC game into the files the Next
remake reads from its SD card. Run it on a computer, then copy the folder it
writes (LSL1/) to the top of the SD card, with LSL1.NEX inside it.

What it writes (the layout is in FORMAT.md):

  LSL1/RES.BIN     every logic, picture, view and sound, plus WORDS.TOK,
                   OBJECT, the pen shapes from AGIDATA.OVL, the IBM
                   font's letters 0-127 and AGIDATA.OVL itself (the PC
                   interpreter's tables and messages), packed into 8K pages so the Next can keep the
                   whole game in memory and never touch the SD card while
                   you play
  LSL1/INDEX.BIN   where each of them is in RES.BIN
  LSL1/LSLCONV.TXT what was read (CRC-32 of each input file) and counts

The resources are copied as they are (the Next's interpreter reads the same
bytes the PC's did). Later steps add the sound conversion (PCjr notes to
AY registers) here.

Usage: python3 lslconv.py [--game DIR] [--out DIR]
  --game  your PC game folder (default ../../Original_IBM/Game_Files/Game)
  --out   where to write the LSL1 folder (default ../Engine/build/sd)
  --font  the IBM EGA ROM's 8x8 letters, 2048 bytes (default
          ../../Original_IBM/ibm-ega__8x8.bin; without it the Next uses
          its own ROM's letters)
Needs Python 3.8 or newer, nothing else.
"""
import argparse
import os
import struct
import sys
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
ORIG_TOOLS = HERE.parent.parent / "Original_IBM" / "tools"
sys.path.insert(0, str(ORIG_TOOLS))
import agi_resources                                    # noqa: E402  (the shared VOL reader)

PAGE = 8192
WINDOW = 2 * PAGE           # the Next maps two pages in a row: a resource must fit in them
TYPES = ["logic", "picture", "view", "sound"]
FILES = ["WORDS.TOK", "OBJECT"]                          # type 4: whole files (then the pens)
PEN_PTRS = 0x160F           # AGIDATA.OVL: 8 pointers to the pen (brush) shapes, sizes 0-7
BIN_LIST = 0x15EF           # (16 words 8000h..0001h just before them: a check it's v2.917's)
IDX_HDR = 0x100
ENTRY = 5                   # page, offset (2), length (2)
SLOTS = 256
VERSION = 3


def find_game(path):
    """the folder holding LOGDIR (the folder given, or one a level or two inside it)"""
    p = Path(path)
    for depth in range(3):
        for d in [p] if depth == 0 else sorted(p.glob("/".join(["*"] * depth))):
            if d.is_dir() and any(f.name.upper() == "LOGDIR" for f in d.iterdir()):
                return d
    raise SystemExit(f"no AGI game (LOGDIR) found in {path}")


def pens(game):
    """the interpreter's 8 circle pen shapes (sizes 0-7, 2n+1 rows of 16 bits
    each) from AGIDATA.OVL, one after the other: 128 bytes (type 4, file 2)"""
    d = Path(agi_resources._find(str(game), "AGIDATA.OVL")).read_bytes()
    if list(struct.unpack_from("<16H", d, BIN_LIST)) != [0x8000 >> i for i in range(16)]:
        raise SystemExit("AGIDATA.OVL isn't the v2.917 one lslconv knows (no pen tables)")
    out = bytearray()
    for size, p in enumerate(struct.unpack_from("<8H", d, PEN_PTRS)):
        out += d[p:p + 2 * (2 * size + 1)]
    return bytes(out)


def pack(items, aligned=()):
    """place each item (bytes) in RES.BIN: returns (data, [(page, offset)]).
    The items numbered in `aligned` start a page."""
    out = bytearray()
    where = []
    for i, data in enumerate(items):
        o = len(out) % PAGE
        if (o and i in aligned) or o + len(data) > WINDOW:   # would run past the second page
            out += bytes(PAGE - o)
        where.append((len(out) // PAGE, len(out) % PAGE))
        out += data
    out += bytes(-len(out) % PAGE)                       # whole pages
    return bytes(out), where


def main():
    ap = argparse.ArgumentParser(description="Make the Spectrum Next remake's files from your PC game.")
    ap.add_argument("--game", default=str(HERE.parent.parent / "Original_IBM" / "Game_Files" / "Game"))
    ap.add_argument("--out", default=str(HERE.parent / "Engine" / "build" / "sd"))
    ap.add_argument("--font", default=str(HERE.parent.parent / "Original_IBM" / "ibm-ega__8x8.bin"))
    a = ap.parse_args()
    game = find_game(a.game)
    out = Path(a.out) / "LSL1"
    out.mkdir(parents=True, exist_ok=True)

    items, keys = [], []
    for t, kind in enumerate(TYPES):
        for n, vol, ofs, payload in agi_resources.iter_resources(str(game), kind):
            if len(payload) > WINDOW:
                raise SystemExit(f"{kind} {n} is {len(payload)} bytes: more than 16K")
            items.append(payload)
            keys.append((t, n))
    for n, name in enumerate(FILES):
        items.append(Path(agi_resources._find(str(game), name)).read_bytes())
        keys.append((len(TYPES), n))
    items.append(pens(game))
    keys.append((len(TYPES), len(FILES)))
    font = Path(a.font)
    if font.is_file():
        f = font.read_bytes()
        if len(f) != 2048:
            raise SystemExit(f"{font}: not an 8x8 font of 256 letters (2048 bytes)")
        items.append(f[:1024])                          # letters 0-127 (type 4, file 3)
    else:
        print(f"(no {font}: the Next will use its own ROM's letters)")
        items.append(b"")                               # (an empty file 3)
    keys.append((len(TYPES), len(FILES) + 1))
    agidata = Path(agi_resources._find(str(game), "AGIDATA.OVL")).read_bytes()
    if len(agidata) != PAGE:
        raise SystemExit("AGIDATA.OVL isn't the v2.917 one lslconv knows (not 8K)")
    items.append(agidata)                               # the interpreter's tables (type 4, file 4)
    keys.append((len(TYPES), len(FILES) + 2))
    res, where = pack(items, aligned={len(items) - 1})
    pages = len(res) // PAGE

    idx = bytearray(PAGE)
    idx[0:8] = b"LSL1IDX" + bytes([VERSION])
    idx[8] = pages
    idx[9] = len(TYPES) + 1
    struct.pack_into("<H", idx, 10, sum(res) & 0xFFFF)
    counts = [0] * (len(TYPES) + 1)
    for t in range(len(TYPES) + 1):
        for n in range(SLOTS):
            idx[IDX_HDR + (t * SLOTS + n) * ENTRY] = 0xFF  # none
    for (t, n), (p, o), data in zip(keys, where, items):
        struct.pack_into("<BHH", idx, IDX_HDR + (t * SLOTS + n) * ENTRY, p, o, len(data))
        counts[t] += 1
    struct.pack_into("<5H", idx, 16, *counts)

    (out / "RES.BIN").write_bytes(res)
    (out / "INDEX.BIN").write_bytes(bytes(idx))
    try:                                # (the game folder as the repo names it, not this computer's path)
        where = Path(game).resolve().relative_to(HERE.parent.parent.resolve()).as_posix()
    except ValueError:
        where = Path(game).name
    lines = ["lslconv: the Spectrum Next remake's files, from " + where, ""]
    for f in sorted(game.iterdir()):
        if f.is_file() and (f.name.upper() in FILES + ["AGIDATA.OVL"] or f.name.upper().endswith("DIR")
                            or f.name.upper().startswith("VOL.")):
            lines.append(f"{f.name:12} {f.stat().st_size:7} bytes  CRC-32 {zlib.crc32(f.read_bytes()):08X}")
    lines += ["", "logics %d, pictures %d, views %d, sounds %d, files %d" % tuple(counts),
              f"RES.BIN {pages} pages ({len(res)} bytes, {len(res) - sum(map(len, items))} spare)"]
    (out / "LSLCONV.TXT").write_text("\n".join(lines) + "\n")
    print("\n".join(lines[-2:]))
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
