#!/usr/bin/env python3
"""
Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen
Original game by Al Lowe (Sierra On-Line)

make_nex.py: packs the assembled program into a .nex file (the Next's own
program format, V1.2), which NextZXOS's browser runs and emulators load
directly. It holds the program only: the game comes from the player's own
files, converted by lslconv, read from the SD card. (After the Lemmings
remake's make_nex.py.)

  CODE.BIN    the program, assembled with its map (CODE.MAP) beside it, at
              8000h-DFFFh: pages 4, 5 and 0 (bank 2 and the lower half of
              bank 0, where the .nex loader puts them)

  PAGE=OV.BIN an overlay (../src/ovl.asm): code assembled at 0000h, put in
              page PAGE, which the program switches into slot 0 to run it

  LABEL:=N    the program's byte at LABEL set to N (build.sh makes LSL1N.NEX,
              the Next's own letters, with rom_font:=1)

Usage: python3 make_nex.py CODE.BIN OUT.NEX [PAGE=OV.BIN ...] [LABEL:=N ...]
"""
import struct
import sys
from pathlib import Path

ORG = 0x8000
PAGE = 8192
BANK = 16384
ORDER = [5, 2, 0, 1, 3, 4] + list(range(6, 112))   # the order banks are stored in
CODE_PAGES = [4, 5, 0]                              # 8000h, A000h, C000h


def main():
    if len(sys.argv) < 3:
        raise SystemExit("usage: make_nex.py CODE.BIN OUT.NEX [PAGE=OV.BIN ...]")
    code = Path(sys.argv[1]).read_bytes()
    labels = {}
    for line in Path(sys.argv[1]).with_suffix(".map").read_text().splitlines():
        if ":" in line:
            a, n = line.split(":", 1)
            labels[n.strip().lstrip(".")] = int(a, 16)
    base = labels["vectors_end"] - len(code)      # (zxbasm's image ends at vectors_end)
    code = bytes(base) + code if base > 0 else code[-base:]
    if labels.get("start") != ORG:
        raise SystemExit("the program must start at 8000h")
    code = code[ORG:]
    if labels["code_end"] > 0xDE00 - 256:
        raise SystemExit(f"the program reaches {labels['code_end']:04X}h: into the stack")
    mem = bytearray(code.ljust(len(CODE_PAGES) * PAGE, b"\0"))
    for arg in sys.argv[3:]:
        if ":=" in arg:
            n, v = arg.split(":=", 1)
            mem[labels[n] - ORG] = int(v, 0)
            print(f"{n} = {int(v, 0)}")
    banks = {}
    for k, p in enumerate(CODE_PAGES):
        b = banks.setdefault(p // 2, bytearray(BANK))
        b[(p & 1) * PAGE:(p & 1) * PAGE + PAGE] = mem[k * PAGE:(k + 1) * PAGE]

    for arg in sys.argv[3:]:
        if ":=" in arg:
            continue
        p, f = arg.split("=", 1)
        p = int(p)
        ov = Path(f).read_bytes()
        if len(ov) > PAGE:
            raise SystemExit(f"{f} is {len(ov)} bytes: more than a page")
        if p in CODE_PAGES or p // 2 in (5, 7):
            raise SystemExit(f"page {p} isn't free for an overlay")
        b = banks.setdefault(p // 2, bytearray(BANK))
        b[(p & 1) * PAGE:(p & 1) * PAGE + len(ov)] = ov
        print(f"{f}: {len(ov)} bytes in page {p}")

    h = bytearray(512)
    h[0:4] = b"Next"
    h[4:8] = b"V1.2"
    h[8] = 0                                    # 768K is enough
    h[9] = len(banks)
    h[10] = 0                                   # no loading screen
    h[11] = 0                                   # black border
    struct.pack_into("<HH", h, 12, 0xDE00, ORG)  # SP (the program sets its own), PC
    for b in banks:
        h[18 + b] = 1
    h[134] = 0                                  # reset the Next registers
    h[135:138] = bytes([3, 1, 5])               # core 3.1.5 or later (Layer 2 320x256)
    h[139] = 0                                  # bank 0 at C000h
    out = bytearray(h)
    for b in ORDER:
        if b in banks:
            out += banks[b]
    Path(sys.argv[2]).write_bytes(out)
    print(f"{sys.argv[2]}: {len(out)} bytes, program {labels['code_end'] - ORG} bytes at {ORG:04X}h")


if __name__ == "__main__":
    main()
