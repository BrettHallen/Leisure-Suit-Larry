#!/usr/bin/env python3
"""Read resources from an AGI v2 game folder (Leisure Suit Larry 1, 1987).
Python 3.8+, standard library only. Shared by the logic and graphics tools.

AGI v2 keeps each resource type in a directory file plus up to three VOL files:

  LOGDIR, PICDIR, VIEWDIR, SNDDIR
      3 bytes per resource number. The high nibble of byte 0 is the VOL file
      number; the other 20 bits (big-endian) are the offset inside that VOL
      file. FF FF FF means "no resource with this number".

  VOL.0, VOL.1, VOL.2
      Each resource starts with a 5-byte header:
        12 34       signature
        vv          VOL number (matches the directory entry)
        ll ll       payload length, little-endian
      The payload follows. In v2 nothing is compressed (v3 games added LZW and
      picture compression; this game is v2.917, so it never uses them).

The only "encryption" in the data files is a simple XOR with the text
"Avis Durgan", used on logic messages and on the OBJECT file. That is handled
in agi_logic.py and agi_object.py.

Usage as a script (run from tools/):
  python3 agi_resources.py [GAME_DIR]        list every resource
Default GAME_DIR: ../Game_Files/Game
"""
import os, sys

DEFAULT_GAME = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Game_Files', 'Game')
DIRS = {'logic': 'LOGDIR', 'picture': 'PICDIR', 'view': 'VIEWDIR', 'sound': 'SNDDIR'}


def _find(game, name):
    """Find a file case-insensitively (DOS names may be upper or lower case)."""
    for f in os.listdir(game):
        if f.lower() == name.lower():
            return os.path.join(game, f)
    raise FileNotFoundError('%s not found in %s' % (name, game))


def load_dir(game, kind):
    """Return {number: (vol, offset)} for one resource type ('logic', 'picture', 'view', 'sound')."""
    data = open(_find(game, DIRS[kind]), 'rb').read()
    out = {}
    for n in range(len(data) // 3):
        b0, b1, b2 = data[n * 3:n * 3 + 3]
        if b0 == 0xFF and b1 == 0xFF and b2 == 0xFF:
            continue
        out[n] = (b0 >> 4, ((b0 & 0x0F) << 16) | (b1 << 8) | b2)
    return out


_vol_cache = {}


def _vol(game, v):
    key = (os.path.abspath(game), v)
    if key not in _vol_cache:
        _vol_cache[key] = open(_find(game, 'VOL.%d' % v), 'rb').read()
    return _vol_cache[key]


def read_resource(game, kind, num, directory=None):
    """Return the payload bytes of one resource. Raises KeyError if it does not exist."""
    vol, ofs = (directory or load_dir(game, kind))[num]
    data = _vol(game, vol)
    if data[ofs:ofs + 2] != b'\x12\x34':
        raise ValueError('%s %d: no 12 34 signature at VOL.%d offset 0x%X' % (kind, num, vol, ofs))
    if data[ofs + 2] != vol:
        raise ValueError('%s %d: header says VOL.%d, directory says VOL.%d' % (kind, num, data[ofs + 2], vol))
    length = data[ofs + 3] | (data[ofs + 4] << 8)
    return data[ofs + 5:ofs + 5 + length]


def iter_resources(game, kind):
    """Yield (number, vol, offset, payload) for every resource of one type, in number order."""
    d = load_dir(game, kind)
    for n in sorted(d):
        yield n, d[n][0], d[n][1], read_resource(game, kind, n, d)


def main():
    game = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_GAME
    for kind in DIRS:
        items = list(iter_resources(game, kind))
        print('%-8s %3d resources, %6d bytes in total' % (kind, len(items), sum(len(p) for *_, p in items)))
        for n, v, o, p in items:
            print('   %3d  VOL.%d @ 0x%05X  %5d bytes' % (n, v, o, len(p)))


if __name__ == '__main__':
    main()
