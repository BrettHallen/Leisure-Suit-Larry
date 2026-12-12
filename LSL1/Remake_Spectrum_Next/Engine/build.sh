#!/bin/sh
# Leisure Suit Larry (1987) - Spectrum Next remake: builds build/LSL1.NEX
# (the IBM font) and build/LSL1N.NEX (the Next's own letters), and
# build/LSL1VIEW.NEX, the viewer of the game's pictures and views.
#
#   ./build.sh
#
# Put LSL1.NEX in the LSL1 folder that lslconv (../Converter) wrote from
# your copy of the PC game, at the top of the SD card (/LSL1/LSL1.NEX, with
# INDEX.BIN and RES.BIN beside it).
# Needs Python 3 and Boriel's zxbasm assembler:  pip3 install zxbasic
set -e
cd "$(dirname "$0")"
if ! command -v zxbasm >/dev/null 2>&1; then
    echo "zxbasm not found: install it with  pip3 install zxbasic" >&2
    exit 1
fi
mkdir -p build
rm -f build/LSL1.NEX build/LSL1N.NEX build/LSL1VIEW.NEX
zxbasm --zxnext src/main.asm -o build/main.bin -M build/main.map
python3 tools/map_labels.py build/main.map build/labels.asm     # (for the overlays: src/ovl.asm)
zxbasm --zxnext src/ov_menu.asm -o build/ov_menu.bin -M build/ov_menu.map
zxbasm --zxnext src/ov_save.asm -o build/ov_save.bin -M build/ov_save.map
zxbasm --zxnext src/ov_debug.asm -o build/ov_debug.bin -M build/ov_debug.map
python3 tools/make_nex.py build/main.bin build/LSL1.NEX 6=build/ov_menu.bin 7=build/ov_save.bin 9=build/ov_debug.bin
# the same with the Next's own letters instead of the IBM font
python3 tools/make_nex.py build/main.bin build/LSL1N.NEX 6=build/ov_menu.bin 7=build/ov_save.bin 9=build/ov_debug.bin rom_font:=1
# the viewer: main.asm with the viewer in (src/viewer.asm)
zxbasm --zxnext src/viewer.asm -o build/viewer.bin -M build/viewer.map
python3 tools/make_nex.py build/viewer.bin build/LSL1VIEW.NEX
if [ -d build/sd/LSL1 ]; then                     # (lslconv's default output: the SD card's folder)
    cp build/LSL1.NEX build/LSL1N.NEX build/LSL1VIEW.NEX build/sd/LSL1/
fi
