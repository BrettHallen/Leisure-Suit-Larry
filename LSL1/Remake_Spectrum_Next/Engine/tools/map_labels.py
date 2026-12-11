#!/usr/bin/env python3
"""
Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen
Original game by Al Lowe (Sierra On-Line)

map_labels.py: the program's labels (zxbasm's map) as EQUs, for the
overlays (src/ovl.asm), which are assembled after it and call into it.

Usage: python3 map_labels.py MAIN.MAP OUT.ASM
"""
import sys
from pathlib import Path

out = ["; made by tools/map_labels.py from the program's map: don't edit"]
for line in Path(sys.argv[1]).read_text().splitlines():
    if ":" not in line:
        continue
    a, n = line.split(":", 1)
    n = n.strip().lstrip(".")
    if n:
        out.append("%-16s EQU $%s" % (n, a.strip()))
Path(sys.argv[2]).write_text("\n".join(out) + "\n")
