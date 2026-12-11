#!/usr/bin/env python3
"""Makes the app icons from title.png (the title screen, 320x200, EGA
colours, taken from a screenshot of the original by Brett: 2026-12-11).

    python3 make_icons.py      (needs Pillow: pip install pillow)

Writes, next to this script:
  AppIcon.icns   macOS (rounded square, as macOS icons are)
  lsl1.ico       Windows (square), used by lsl1.rc
  ../src/app/icon.h   a 64x64 copy built into the program, for the window
                       icon on Windows and Linux
The art is stretched to 4:3, the way a PC monitor showed 320x200.
"""
import io
import os
import struct
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
CYAN = (85, 255, 255, 255)


def art(width):
    t = Image.open(os.path.join(HERE, 'title.png')).convert('RGBA')
    big = t.resize((960, 600), Image.NEAREST).resize((960, 720), Image.NEAREST)
    return big.resize((width, width * 3 // 4), Image.NEAREST)


def mac_icon(size=1024):
    body = size * 824 // 1024
    m = (size - body) // 2
    bg = Image.new('RGBA', (body, body), CYAN)
    a = art(body - body // 20)
    bg.paste(a, ((body - a.size[0]) // 2, (body - a.size[1]) // 2))
    mask = Image.new('L', (body, body), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, body - 1, body - 1), radius=body * 185 // 824, fill=255)
    out = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    out.paste(bg, (m, m), mask)
    return out


def square_icon(size=1024):
    out = Image.new('RGBA', (size, size), CYAN)
    a = art(size - size // 32)
    out.paste(a, ((size - a.size[0]) // 2, (size - a.size[1]) // 2))
    return out


def png(img):
    b = io.BytesIO()
    img.save(b, 'PNG')
    return b.getvalue()


def write_icns(path, big):
    # PNG-backed entries: ic07 128, ic08 256, ic09 512, ic10 1024 (512@2x),
    # ic11 32 (16@2x), ic12 64 (32@2x), ic13 256 (128@2x), ic14 512 (256@2x)
    sizes = [('ic07', 128), ('ic08', 256), ('ic09', 512), ('ic10', 1024),
             ('ic11', 32), ('ic12', 64), ('ic13', 256), ('ic14', 512)]
    chunks = b''
    for kind, s in sizes:
        data = png(big.resize((s, s), Image.LANCZOS))
        chunks += kind.encode() + struct.pack('>I', len(data) + 8) + data
    with open(path, 'wb') as f:
        f.write(b'icns' + struct.pack('>I', len(chunks) + 8) + chunks)


def write_header(path, img):
    small = img.resize((64, 64), Image.LANCZOS).convert('RGBA')
    px = small.tobytes()
    with open(path, 'w') as f:
        f.write('/* icon.h - the window icon, 64x64 RGBA. Made by icon/make_icons.py\n'
                ' * from the title screen (Brett OK\'d shipping it, 2026-12-11). */\n')
        f.write('static const unsigned char icon_rgba[64 * 64 * 4] = {\n')
        for i in range(0, len(px), 16):
            f.write('    ' + ', '.join('%d' % b for b in px[i:i + 16]) + ',\n')
        f.write('};\n')


def main():
    write_icns(os.path.join(HERE, 'AppIcon.icns'), mac_icon())
    sq = square_icon()
    sq.save(os.path.join(HERE, 'lsl1.ico'), sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
    write_header(os.path.join(HERE, '..', 'src', 'app', 'icon.h'), sq)
    print('AppIcon.icns, lsl1.ico, ../src/app/icon.h written')


if __name__ == '__main__':
    main()
