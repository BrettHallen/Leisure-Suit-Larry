#!/usr/bin/env python3
"""Check the remake's picture and view drawing against the Python extractor.

TL;DR
  cmake -S . -B build && cmake --build build      (from Remake_SDL3/)
  python3 test/check_graphics.py

The extractor (Original_IBM/tools/extract_graphics.py) was checked pixel for
pixel against the real 1987 interpreter running in DOSBox. This script draws
every picture (visual and priority) and every view cel in every display mode
with the remake's C code (build/lslshot) and with the extractor, and compares
the colours of every pixel. Python 3.8+, standard library only.

Options: --game DIR (default ../Original_IBM/Game_Files/Game)
         --shot PATH to lslshot (default build/lslshot)
         --modes ega,cga_rgb,cga_comp,hercules
"""
import argparse, os, struct, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
TOOLS = os.path.join(ROOT, '..', 'Original_IBM', 'tools')
sys.path.insert(0, TOOLS)
import extract_graphics as eg            # noqa: E402
from agi_resources import load_dir, read_resource  # noqa: E402

MODES = ['ega', 'cga_rgb', 'cga_comp', 'hercules']


def rgb_list(pix, pal):
    return [tuple(pal[p]) if p < len(pal) else None for p in pix]


def read_ppm(path):
    d = open(path, 'rb').read()
    parts = d.split(b'\n', 3)
    w, h = map(int, parts[1].split())
    body = parts[3]
    return w, h, [tuple(body[i:i + 3]) for i in range(0, w * h * 3, 3)]


def read_cels(path):
    d = open(path, 'rb').read()
    assert d[:4] == b'LSLV'
    n = struct.unpack_from('<I', d, 4)[0]
    p, out = 8, []
    for _ in range(n):
        w, h = struct.unpack_from('<HH', d, p); p += 4
        words = struct.unpack_from('<%dI' % (w * h), d, p); p += 4 * w * h
        out.append((w, h, [None if v == 0xFF000000 else (v >> 16, (v >> 8) & 255, v & 255) for v in words]))
    return out


def first_diff(a, b, w):
    for i, (x, y) in enumerate(zip(a, b)):
        if x != y:
            return 'first at x=%d y=%d: remake %s, extractor %s' % (i % w, i // w, x, y)
    return 'sizes differ'


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--game', default=os.path.join(ROOT, '..', 'Original_IBM', 'Game_Files', 'Game'))
    ap.add_argument('--shot', default=os.path.join(ROOT, 'build', 'lslshot'))
    ap.add_argument('--modes', default=','.join(MODES))
    a = ap.parse_args()
    modes = a.modes.split(',')
    t = eg.DriverTables(a.game)
    fails = checks = 0
    tmp = tempfile.mkdtemp()

    picdir = load_dir(a.game, 'picture')
    for n in sorted(picdir):
        p = eg.Picture(read_resource(a.game, 'picture', n, picdir), t)
        for m in modes:
            for which, buf in (('visual', p.vis), ('priority', p.pri)):
                (_, w, h, pix, pal), = eg.render_modes(160, 168, buf, t, False, [m])
                want = rgb_list(pix, pal)
                out = os.path.join(tmp, 'p.ppm')
                args = [a.shot, a.game, 'pic', str(n), m] + (['priority'] if which == 'priority' else []) + [out]
                subprocess.run(args, check=True)
                gw, gh, got = read_ppm(out)
                checks += 1
                if (gw, gh) != (w, h) or got != want:
                    fails += 1
                    print('FAIL picture %d %s %s: %s' % (n, which, m, first_diff(got, want, w)))

    viewdir = load_dir(a.game, 'view')
    for n in sorted(viewdir):
        v = eg.parse_view(read_resource(a.game, 'view', n, viewdir))
        cels = [c for l in v['loops'] for c in l['cels']]
        for m in modes:
            out = os.path.join(tmp, 'v.bin')
            subprocess.run([a.shot, a.game, 'view', str(n), m, out], check=True)
            got = read_cels(out)
            state = {}
            checks += 1
            bad = None
            for i, c in enumerate(cels):
                w, h, pix, pal = eg.cel_image(c, m, t, state)
                blank = len(pal) - 1
                want = [None if q == blank else tuple(pal[q]) for q in pix]
                gw, gh, g = got[i]
                if (gw, gh) != (w, h) or g != want:
                    bad = 'cel %d: %s' % (i, first_diff(g, want, w))
                    break
            if bad:
                fails += 1
                print('FAIL view %d %s %s' % (n, m, bad))

    print('%d checks, %d failed' % (checks, fails))
    sys.exit(1 if fails else 0)


if __name__ == '__main__':
    main()
