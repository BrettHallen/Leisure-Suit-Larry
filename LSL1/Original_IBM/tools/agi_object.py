#!/usr/bin/env python3
"""Read the inventory item list (OBJECT file) of an AGI v2 game. Python 3.8+.

The whole file is XORed with the repeating text "Avis Durgan". Once decoded:
  bytes 0-1   little-endian offset of the name area, counted from byte 3
              (it equals 3 x the number of items)
  byte 2      how many animated screen objects the interpreter should allocate
  then, from byte 3, one 3-byte entry per item:
              2 bytes  name offset (little-endian, counted from byte 3)
              1 byte   starting room (255 = carried by the player, 0 = nowhere)
  then the zero-terminated item names.
Item 0 is a placeholder ("?") that the game never uses.

Usage: python3 agi_object.py [GAME_DIR]
"""
import sys
from agi_resources import DEFAULT_GAME, _find

KEY = b'Avis Durgan'


def xor_avis(data):
    return bytes(b ^ KEY[i % len(KEY)] for i, b in enumerate(data))


def load_objects(game):
    """Return (max_screen_objects, [(name, start_room), ...])."""
    raw = open(_find(game, 'OBJECT'), 'rb').read()
    d = xor_avis(raw)
    names_at = d[0] | (d[1] << 8)
    if names_at % 3 or names_at + 3 > len(d):     # some early games were not encrypted
        d = raw; names_at = d[0] | (d[1] << 8)
    items = []
    for i in range(names_at // 3):
        p = 3 + i * 3
        nofs = 3 + (d[p] | (d[p + 1] << 8))
        name = d[nofs:d.index(0, nofs)].decode('latin-1')
        items.append((name, d[p + 2]))
    return d[2], items


def main():
    game = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_GAME
    maxobj, items = load_objects(game)
    print('%d items, room for %d animated objects' % (len(items), maxobj))
    for i, (n, r) in enumerate(items):
        print('%3d  room %3d  %s' % (i, r, n))


if __name__ == '__main__':
    main()
