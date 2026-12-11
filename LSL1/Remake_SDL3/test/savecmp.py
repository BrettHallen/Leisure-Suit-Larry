#!/usr/bin/env python3
"""Compare two saved games (the original's format), block by block.

TL;DR:
    python3 test/savecmp.py build/sv/agisim/lllllsg.1 build/sv/port/sierra/lllllsg.1

Left out on purpose: v8 (free memory), the bytes after the end of each
string, and the object fields that are pointers into the original's memory
(only whether they are 0 is compared). Prints the differences; the exit
status is 1 if there are any. Python 3.8+.
"""
import struct
import sys

OBJ_SIZE = 0x2B
OBJ_POINTERS = (0x08, 0x0C, 0x10, 0x12, 0x14)
DS_NAMES = [(0x0002, 7, 'game id'), (0x0009, 256, 'vars'), (0x0109, 32, 'flags'), (0x0129, 4, 'clock'),
            (0x012D, 2, 'horizon'), (0x012F, 2, '012F'), (0x0131, 8, 'block'), (0x0139, 2, 'player control'),
            (0x013B, 2, 'picture'), (0x013D, 2, 'block on'), (0x013F, 2, '013F'), (0x0141, 2, 'script size'),
            (0x0143, 2, 'script count'), (0x0145, 156, 'key map'), (0x01E1, 44, '01E1'),
            (0x020D, 960, 'strings'), (0x05CD, 0x14, 'text settings'), (0x05E1, 2, 'push.script')]


def blocks(path):
    d = open(path, 'rb').read()
    out, p = [d[:31]], 31
    while p + 2 <= len(d):
        n = d[p] | d[p + 1] << 8
        out.append(d[p + 2:p + 2 + n])
        p += 2 + n
    return out


def main():
    a, b = blocks(sys.argv[1]), blocks(sys.argv[2])
    diffs = []
    if a[0] != b[0]:
        diffs.append('description: %r / %r' % (a[0], b[0]))
    if len(a) != len(b):
        diffs.append('%d / %d blocks' % (len(a) - 1, len(b) - 1))
    names = ['', 'DS:0002..05E2', 'objects', 'OBJECT data', 'script', 'logic table']
    for i in range(1, min(len(a), len(b))):
        x, y = a[i], b[i]
        if len(x) != len(y):
            diffs.append('%s: length %d / %d' % (names[i], len(x), len(y)))
            continue
        for k in range(len(x)):
            if x[k] == y[k]:
                continue
            if i == 1:
                ds = k + 2
                if ds == 0x0009 + 8:
                    continue                    # v8
                if 0x020D <= ds < 0x05CD:
                    s = (ds - 0x020D) // 40 * 40 + 0x020D - 2
                    if 0 in x[s:k] and 0 in y[s:k]:
                        continue                # after the end of the string
                what = next((n for o, l, n in DS_NAMES if o <= ds < o + l), '?')
                diffs.append('DS:%04X (%s): %02x / %02x' % (ds, what, x[k], y[k]))
            elif i == 2:
                obj, f = divmod(k, OBJ_SIZE)
                p = next((q for q in OBJ_POINTERS if q <= f < q + 2), None)
                if p is not None:
                    if (x[obj * OBJ_SIZE + p:obj * OBJ_SIZE + p + 2] == b'\0\0') == \
                       (y[obj * OBJ_SIZE + p:obj * OBJ_SIZE + p + 2] == b'\0\0'):
                        continue
                diffs.append('object %d +%02X: %02x / %02x' % (obj, f, x[k], y[k]))
            else:
                diffs.append('%s byte %d: %02x / %02x' % (names[i], k, x[k], y[k]))
    for d in diffs[:60]:
        print(d)
    print('%d differences' % len(diffs))
    sys.exit(1 if diffs else 0)


if __name__ == '__main__':
    main()
