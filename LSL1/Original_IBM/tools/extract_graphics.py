#!/usr/bin/env python3
"""Extract the pictures (backgrounds) and views (sprites) from your own copy
of Leisure Suit Larry 1 (1987 AGI, interpreter v2.917) and save them as PNGs.
Python 3.8+, standard library only.

TL;DR
  cd LSL1/Original_IBM/tools
  python3 extract_graphics.py
  open ../extracted/graphics/

What you get (see docs/GRAPHICS.md for the full story):
  pictures/native/    160x168 visual + priority screens, 1 PNG pixel per AGI pixel
  pictures/ega/       as the EGA, VGA and Tandy drivers show them (320x168)
  pictures/cga_rgb/   CGA on an RGB monitor (the "-r" option, 320x168, 4 colours)
  pictures/cga_comp/  CGA on a composite monitor (the default CGA mode, 640x168)
  pictures/hercules/  Hercules mono (640x336)
  views/<mode>/       one sprite sheet per view: a row per loop, cels left to right
  views/views.json    loop and cel sizes, mirroring, descriptions, sheet positions
  views/views.txt     the same, easy to read
  index.html          open in a browser to see everything at once

How it works, in short:
  * agi_resources.py finds each picture and view in the VOL files
    (PICDIR and VIEWDIR say which VOL file and where).
  * Pictures are drawing commands (F0-FA, FF ends). They are replayed into a
    160x168 visual screen and a 160x168 priority screen, as the interpreter does.
  * Views are run-length encoded cels grouped into loops.
  * Pen shapes and the CGA and Hercules colour tables are read from your own
    AGIDATA.OVL, so the output matches what the original drivers draw.

Usage:
  python3 extract_graphics.py [--game DIR] [--out DIR] [--modes LIST]
                              [--pics N,N-N] [--views N,N-N] [--cels]
Defaults: --game ../Game_Files/Game  --out ../extracted/graphics
          --modes native,ega,cga_rgb,cga_comp,hercules
"""
import argparse, json, os, struct, sys, zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from agi_resources import load_dir, read_resource  # noqa: E402

PIC_W, PIC_H = 160, 168

# The standard 16 EGA/CGA RGBI colours (hardware, not game data).
EGA = [(0x00, 0x00, 0x00), (0x00, 0x00, 0xAA), (0x00, 0xAA, 0x00), (0x00, 0xAA, 0xAA),
       (0xAA, 0x00, 0x00), (0xAA, 0x00, 0xAA), (0xAA, 0x55, 0x00), (0xAA, 0xAA, 0xAA),
       (0x55, 0x55, 0x55), (0x55, 0x55, 0xFF), (0x55, 0xFF, 0x55), (0x55, 0xFF, 0xFF),
       (0xFF, 0x55, 0x55), (0xFF, 0x55, 0xFF), (0xFF, 0xFF, 0x55), (0xFF, 0xFF, 0xFF)]

# CGA_GRAF.OVL in "-r" (RGB) mode sets background colour 1 (blue) and
# palette 0 (int 10h AH=0Bh, BX=0001h then BX=0100h). So the 4 colours are:
CGA_RGB = [EGA[1], EGA[2], EGA[4], EGA[6]]          # blue, green, red, brown

# Hercules is one colour on black. White here; amber or green was the monitor.
HERC_ON, HERC_OFF = (0xFF, 0xFF, 0xFF), (0x00, 0x00, 0x00)


# --------------------------------------------------------------------------
# Tiny PNG writer (indexed colour, optional transparent index)
# --------------------------------------------------------------------------
def write_png(path, w, h, pix, palette, transparent=None):
    """pix: bytes/bytearray of w*h palette indices."""
    def chunk(t, d):
        c = struct.pack('>I', len(d)) + t + d
        return c + struct.pack('>I', zlib.crc32(t + d) & 0xFFFFFFFF)
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw += pix[y * w:(y + 1) * w]
    plte = b''.join(bytes(c) for c in palette)
    out = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', w, h, 8, 3, 0, 0, 0))
    out += chunk(b'PLTE', plte)
    if transparent is not None:
        out += chunk(b'tRNS', bytes([255] * transparent + [0]))
    out += chunk(b'IDAT', zlib.compress(bytes(raw), 9)) + chunk(b'IEND', b'')
    with open(path, 'wb') as f:
        f.write(out)


# --------------------------------------------------------------------------
# Driver tables from AGIDATA.OVL (the interpreter's data segment; file offset
# = DS offset). Offsets are for the v2.917 AGIDATA.OVL dated 1 Dec 1987.
# --------------------------------------------------------------------------
class DriverTables:
    BIN_LIST = 0x15EF    # 16 words 8000h..0001h, tested by the brush code (AGI 0x66E7)
    PEN_PTRS = 0x160F    # 8 word pointers to the circle shapes, sizes 0-7 (AGI 0x666D)
    CGA_PIC = 0x1D2C     # 16 x 3 bytes: composite code, RGB odd-row, RGB even-row (CGA_GRAF 0015)
    CGA_VIEW_COMP = 0x1D5C  # 16 bytes, view colours in composite mode (CGA_GRAF 0090)
    CGA_VIEW_RGB = 0x1D6C   # 16 bytes, view colours in RGB mode (CGA_GRAF 004C)
    HERC = 0x1D9E        # 16 x 8 bytes: 4 row phases x 2 scan lines (HGC_GRAF 00C8)

    def __init__(self, game):
        d = open(os.path.join(game, 'AGIDATA.OVL'), 'rb').read()
        self.bin_list = list(struct.unpack_from('<16H', d, self.BIN_LIST))
        if self.bin_list != [0x8000 >> i for i in range(16)]:
            sys.exit('AGIDATA.OVL is not the v2.917 one this tool knows (brush table not found).')
        ptrs = struct.unpack_from('<8H', d, self.PEN_PTRS)
        self.circles = []
        for size, p in enumerate(ptrs):
            self.circles.append(list(struct.unpack_from('<%dH' % (2 * size + 1), d, p)))
        self.cga_pic = [tuple(d[self.CGA_PIC + 3 * c:self.CGA_PIC + 3 * c + 3]) for c in range(16)]
        self.cga_view_comp = list(d[self.CGA_VIEW_COMP:self.CGA_VIEW_COMP + 16])
        self.cga_view_rgb = list(d[self.CGA_VIEW_RGB:self.CGA_VIEW_RGB + 16])
        self.herc = list(d[self.HERC:self.HERC + 128])
        if self.cga_pic[15] != (15, 15, 15) or self.herc[120:128] != [0xFF] * 8 or self.herc[:8] != [0] * 8:
            sys.exit('AGIDATA.OVL colour tables are not where this tool expects.')


# --------------------------------------------------------------------------
# Picture drawing (a port of the interpreter's picture code, AGI 0x65AE on)
# --------------------------------------------------------------------------
class Picture:
    def __init__(self, data, tables):
        self.d, self.t = data, tables
        self.vis = bytearray([15] * (PIC_W * PIC_H))
        self.pri = bytearray([4] * (PIC_W * PIC_H))
        self.pos = 0
        self.vis_on = self.pri_on = False
        self.vis_col, self.pri_col = 15, 4
        self.pat_code = self.pat_num = 0
        self.draw()

    # --- data stream
    def byte(self):
        b = self.d[self.pos] if self.pos < len(self.d) else 0xFF
        self.pos += 1
        return b

    def param(self):
        """Next byte if it is a parameter (< F0), else None (and leave it)."""
        b = self.byte()
        if b >= 0xF0:
            self.pos -= 1
            return None
        return b

    def coords(self):
        x = self.param()
        if x is None:
            return None
        y = self.param()
        if y is None:
            return None
        return x, y

    # --- pixels
    def plot(self, x, y):
        if 0 <= x < PIC_W and 0 <= y < PIC_H:
            i = y * PIC_W + x
            if self.vis_on:
                self.vis[i] = self.vis_col
            if self.pri_on:
                self.pri[i] = self.pri_col

    def line(self, x1, y1, x2, y2):
        x1 = min(max(x1, 0), PIC_W - 1); x2 = min(max(x2, 0), PIC_W - 1)
        y1 = min(max(y1, 0), PIC_H - 1); y2 = min(max(y2, 0), PIC_H - 1)
        if x1 == x2:
            for y in range(min(y1, y2), max(y1, y2) + 1):
                self.plot(x1, y)
            return
        if y1 == y2:
            for x in range(min(x1, x2), max(x1, x2) + 1):
                self.plot(x, y1)
            return
        sx = 1 if x2 > x1 else -1; dx = abs(x2 - x1)
        sy = 1 if y2 > y1 else -1; dy = abs(y2 - y1)
        if dy > dx:
            n = det = dy; ex, ey = dy // 2, 0
        else:
            n = det = dx; ex, ey = 0, dx // 2
        x, y = x1, y1
        self.plot(x, y)
        while n > 0:
            ey += dy
            if ey >= det:
                ey -= det; y += sy
            ex += dx
            if ex >= det:
                ex -= det; x += sx
            self.plot(x, y)
            n -= 1

    def fill_ok(self, x, y):
        if not (0 <= x < PIC_W and 0 <= y < PIC_H):
            return False
        i = y * PIC_W + x
        if not self.pri_on and self.vis_on and self.vis_col != 15:
            return self.vis[i] == 15
        if self.pri_on and not self.vis_on and self.pri_col != 4:
            return self.pri[i] == 4
        return self.vis_on and self.vis[i] == 15 and self.vis_col != 15

    def fill(self, x, y):
        if not self.vis_on and not self.pri_on:
            return
        stack = [(x, y)]
        while stack:
            x, y = stack.pop()
            if not self.fill_ok(x, y):
                continue
            while self.fill_ok(x - 1, y):
                x -= 1
            up = down = True
            while self.fill_ok(x, y):
                self.plot(x, y)
                if self.fill_ok(x, y - 1):
                    if up:
                        stack.append((x, y - 1)); up = False
                else:
                    up = True
                if self.fill_ok(x, y + 1):
                    if down:
                        stack.append((x, y + 1)); down = False
                else:
                    down = True
                x += 1

    def brush(self, x, y):
        """AGI 0x6663. Pen size 0-7, circle or square, solid or splatter."""
        size = self.pat_code & 7
        rows = self.t.circles[size]
        px = x * 2 - size
        px = max(px, 0)
        px = min(px, 320 - 2 * size) // 2
        py = max(y - size, 0)
        py = min(py, 167 - 2 * size)
        t = self.pat_num | 1
        width = (2 * size + 1) * 2
        for r in range(2 * size + 1):
            word = rows[r]
            cx = px
            for b in range(0, width + 1, 4):
                if (self.pat_code & 0x10) or (self.t.bin_list[b >> 1] & word):
                    draw = True
                    if self.pat_code & 0x20:
                        carry = t & 1
                        t >>= 1
                        if carry:
                            t ^= 0xB8
                        draw = (t & 3) == 2
                    if draw:
                        self.plot(cx, py + r)
                cx += 1

    # --- command loop
    def draw(self):
        while self.pos < len(self.d):
            op = self.byte()
            if op == 0xFF:
                return
            if op == 0xF0:
                self.vis_col = self.byte() & 0x0F; self.vis_on = True
            elif op == 0xF1:
                self.vis_on = False
            elif op == 0xF2:
                self.pri_col = self.byte() & 0x0F; self.pri_on = True
            elif op == 0xF3:
                self.pri_on = False
            elif op in (0xF4, 0xF5):
                c = self.coords()
                if c is None:
                    continue
                x, y = c
                self.plot(x, y)
                horiz = op == 0xF5
                while True:
                    v = self.param()
                    if v is None:
                        break
                    if horiz:
                        self.line(x, y, v, y); x = v
                    else:
                        self.line(x, y, x, v); y = v
                    horiz = not horiz
            elif op == 0xF6:
                c = self.coords()
                if c is None:
                    continue
                x, y = c
                self.plot(x, y)
                while True:
                    c = self.coords()
                    if c is None:
                        break
                    self.line(x, y, c[0], c[1]); x, y = c
            elif op == 0xF7:
                c = self.coords()
                if c is None:
                    continue
                x, y = c
                self.plot(x, y)
                while True:
                    v = self.param()
                    if v is None:
                        break
                    dx, dy = (v >> 4) & 0x0F, v & 0x0F
                    if dx & 8:
                        dx = -(dx & 7)
                    if dy & 8:
                        dy = -(dy & 7)
                    self.line(x, y, x + dx, y + dy); x += dx; y += dy
            elif op == 0xF8:
                while True:
                    c = self.coords()
                    if c is None:
                        break
                    self.fill(*c)
            elif op == 0xF9:
                self.pat_code = self.byte()
            elif op == 0xFA:
                while True:
                    if self.pat_code & 0x20:
                        v = self.param()
                        if v is None:
                            break
                        self.pat_num = v
                    c = self.coords()
                    if c is None:
                        break
                    self.brush(*c)
            # anything else is skipped, as the interpreter does


# --------------------------------------------------------------------------
# Views
# --------------------------------------------------------------------------
def encode_runs(row):
    """Pixels -> [(colour, length)] with at most 15 per run, as AGI stores them."""
    out = []
    for c in row:
        if out and out[-1][0] == c and out[-1][1] < 15:
            out[-1] = (c, out[-1][1] + 1)
        else:
            out.append((c, 1))
    return out


def parse_view(d):
    loops_n = d[2]
    desc_ofs = struct.unpack_from('<H', d, 3)[0]
    desc = ''
    if desc_ofs:
        e = d.index(0, desc_ofs) if 0 in d[desc_ofs:] else len(d)
        desc = d[desc_ofs:e].decode('latin-1')
    loops = []
    for ln in range(loops_n):
        lo = struct.unpack_from('<H', d, 5 + 2 * ln)[0]
        cels = []
        for cn in range(d[lo]):
            co = lo + struct.unpack_from('<H', d, lo + 1 + 2 * cn)[0]
            w, h, tm = d[co], d[co + 1], d[co + 2]
            key = tm & 0x0F
            mirror_of = (tm >> 4) & 7 if tm & 0x80 else None
            mirrored = mirror_of is not None and mirror_of != ln
            pix = bytearray([key] * (w * h))
            runs = []          # per row: [(colour, length), ...] as stored
            p = co + 3
            for y in range(h):
                x = 0
                row = []
                while True:
                    b = d[p]; p += 1
                    if b == 0:
                        break
                    col, n = b >> 4, b & 0x0F
                    row.append((col, n))
                    for _ in range(n):
                        if x < w:
                            pix[y * w + x] = col
                        x += 1
                runs.append(row)
            if mirrored:
                # The interpreter flips the cel data in memory before drawing.
                pix = bytearray(b for y in range(h) for b in reversed(pix[y * w:(y + 1) * w]))
                runs = [encode_runs(pix[y * w:(y + 1) * w]) for y in range(h)]
            cels.append({'w': w, 'h': h, 'key': key, 'mirrored': mirrored,
                         'mirror_bits': tm >> 4, 'offset': co, 'pix': pix, 'runs': runs})
        loops.append({'offset': lo, 'cels': cels})
    return {'description': desc, 'unknown_header': list(d[0:2]), 'loops': loops}


# --------------------------------------------------------------------------
# Display modes: turn 160-wide AGI colour indices into screen pixels.
# Each returns (width, height, pixels, palette).
# --------------------------------------------------------------------------
def to_native(w, h, pix):
    return w, h, bytes(pix), EGA + [(0, 0, 0)]


def to_ega(w, h, pix):
    out = bytearray()
    for y in range(h):
        for c in pix[y * w:(y + 1) * w]:
            out += bytes((c, c))
    return 2 * w, h, out, EGA + [(0, 0, 0)]


def to_cga_rgb(w, h, pix, t, is_view, y0=0):
    """CGA_GRAF 01F1: each AGI pixel is a nibble = two 320-mode pixels.
    Pictures: odd rows use table byte 1, even rows byte 2 (AGI 0x5457).
    Views: one code for all rows, from the RGB view table."""
    out = bytearray()
    for y in range(h):
        for c in pix[y * w:(y + 1) * w]:
            if c >= 16:
                out += bytes((4, 4)); continue
            if is_view:
                n = t.cga_view_rgb[c] & 0x0F
            else:
                n = t.cga_pic[c][1] if (y + y0) & 1 else t.cga_pic[c][2]
            out += bytes((n >> 2, n & 3))
    return 2 * w, h, out, CGA_RGB + [(0, 0, 0)]


def to_cga_comp(w, h, pix, t, is_view):
    """Composite: the nibble is 4 hi-res pixels; shown as one artifact colour."""
    out = bytearray()
    for y in range(h):
        for c in pix[y * w:(y + 1) * w]:
            if c >= 16:
                out += bytes([16] * 4); continue
            n = (t.cga_view_comp[c] if is_view else t.cga_pic[c][0]) & 0x0F
            out += bytes([n] * 4)
    return 4 * w, h, out, COMPOSITE_RGB + [(0, 0, 0)]


def to_cga_comp_mono(w, h, pix, t, is_view):
    """The raw 640-wide bit pattern the composite mode actually puts in video memory."""
    out = bytearray()
    for y in range(h):
        for c in pix[y * w:(y + 1) * w]:
            if c >= 16:
                out += bytes([2] * 4); continue
            n = (t.cga_view_comp[c] if is_view else t.cga_pic[c][0]) & 0x0F
            out += bytes((n >> 3 & 1, n >> 2 & 1, n >> 1 & 1, n & 1))
    return 4 * w, h, out, [HERC_OFF, HERC_ON, (0, 0, 0)]


def to_hercules(w, h, pix, t, x0=0, y0=0):
    """HGC_GRAF 0099: each AGI pixel is 4x2 mono pixels. Pattern byte =
    table[colour*8 + (row & 3)*2 + scanline]; even x uses the high nibble."""
    out = bytearray(4 * w * 2 * h)
    W = 4 * w
    for y in range(h):
        ph = ((y + y0) & 3) * 2
        for x in range(w):
            c = pix[y * w + x]
            for line in range(2):
                o = (2 * y + line) * W + 4 * x
                if c >= 16:
                    out[o:o + 4] = bytes([2] * 4); continue
                b = t.herc[c * 8 + ph + line]
                n = b >> 4 if (x + x0) % 2 == 0 else b & 0x0F
                out[o:o + 4] = bytes((n >> 3 & 1, n >> 2 & 1, n >> 1 & 1, n & 1))
    return W, 2 * h, out, [HERC_OFF, HERC_ON, (0, 0, 0)]


# Composite artifact colours for nibble patterns 0-15 (left pixel = bit 3),
# measured from DOSBox 0.74 (machine=cga) showing 16 solid bars in the mode
# CGA_GRAF.OVL sets up (port 3D8h = 1Ah, 3D9h = 27h). A real monitor differs a
# bit, and real composite colours bleed into their neighbours.
COMPOSITE_RGB = [
    (0, 0, 0), (0, 80, 0), (18, 33, 147), (0, 114, 146),
    (101, 3, 84), (84, 84, 84), (119, 37, 168), (102, 117, 168),
    (65, 50, 0), (48, 130, 0), (84, 84, 84), (66, 164, 83),
    (167, 53, 21), (149, 134, 20), (168, 87, 168), (168, 168, 168)]


# --------------------------------------------------------------------------
# View cels per display mode. Each returns (width, height, pixels, palette)
# with the last palette entry meaning "no pixel".
# --------------------------------------------------------------------------
SCALE = {'native': (1, 1), 'ega': (2, 1), 'cga_rgb': (2, 1), 'cga_comp': (4, 1),
         'cga_comp_mono': (4, 1), 'hercules': (4, 2)}


def cel_cga(c, mode, t, state):
    """CGA_GRAF 0037 converts a whole view in memory when it loads, cel by cel.
    RGB mode: it copies the view table, then for each cel sets the entry for that
    cel's transparent colour to 44h, and the entry stays changed for the next
    cels. Code 4 then means transparent when drawing. Composite uses its own
    table unchanged."""
    if mode == 'cga_rgb':
        table = state.setdefault('rgb', list(t.cga_view_rgb))
        table[c['key']] = 0x44
    else:
        table = t.cga_view_comp
    keycode = table[c['key']] & 0x0F
    w, h = c['w'], c['h']
    codes = [None if (table[p] & 0x0F) == keycode else table[p] & 0x0F for p in c['pix']]
    if mode == 'cga_rgb':
        out = bytearray()
        for n in codes:
            out += bytes((4, 4)) if n is None else bytes((n >> 2, n & 3))
        return 2 * w, h, out, CGA_RGB + [(0, 0, 0)]
    out = bytearray()
    for n in codes:
        if mode == 'cga_comp':
            out += bytes([16] * 4) if n is None else bytes([n] * 4)
        else:
            out += bytes([2] * 4) if n is None else bytes((n >> 3 & 1, n >> 2 & 1, n >> 1 & 1, n & 1))
    if mode == 'cga_comp':
        return 4 * w, h, out, COMPOSITE_RGB + [(0, 0, 0)]
    return 4 * w, h, out, [HERC_OFF, HERC_ON, (0, 0, 0)]


def cel_hercules(c, t):
    """HGC_OBJS 00DF draws cels straight into the Hercules screen buffer.
    Two quirks differ from pictures: the row phase comes from a counter that
    starts at the cel height and counts down (not the screen row), and the
    first pixel of every run uses the high nibble of the pattern, then they
    alternate. So a sprite looks the same wherever it stands."""
    w, h = c['w'], c['h']
    W = 4 * w
    out = bytearray([2] * (W * 2 * h))
    for r, row in enumerate(c['runs']):
        ph = ((h - r) & 3) * 2
        x = 0
        for col, n in row:
            if col != c['key']:
                for i in range(n):
                    if x + i >= w:
                        break
                    for line in range(2):
                        b = t.herc[col * 8 + ph + line]
                        nib = b >> 4 if i % 2 == 0 else b & 0x0F
                        o = (2 * r + line) * W + 4 * (x + i)
                        out[o:o + 4] = bytes((nib >> 3 & 1, nib >> 2 & 1, nib >> 1 & 1, nib & 1))
            x += n
    return W, 2 * h, out, [HERC_OFF, HERC_ON, (0, 0, 0)]


def cel_image(c, mode, t, state):
    if mode in ('cga_rgb', 'cga_comp', 'cga_comp_mono'):
        return cel_cga(c, mode, t, state)
    if mode == 'hercules':
        return cel_hercules(c, t)
    pix = bytearray(16 if b == c['key'] else b for b in c['pix'])
    return (to_native if mode == 'native' else to_ega)(c['w'], c['h'], pix)


def render_modes(w, h, pix, t, is_view, modes):
    """Yield (mode, width, height, pixels, palette)."""
    for m in modes:
        if m == 'native':
            r = to_native(w, h, pix)
        elif m == 'ega':
            r = to_ega(w, h, pix)
        elif m == 'cga_rgb':
            r = to_cga_rgb(w, h, pix, t, is_view)
        elif m == 'cga_comp':
            r = to_cga_comp(w, h, pix, t, is_view)
        elif m == 'cga_comp_mono':
            r = to_cga_comp_mono(w, h, pix, t, is_view)
        elif m == 'hercules':
            r = to_hercules(w, h, pix, t)
        else:
            continue
        yield (m,) + r


# --------------------------------------------------------------------------
# Main
# --------------------------------------------------------------------------
def write_gallery(out, modes, pics, views):
    """A simple index.html to flick through everything in a browser."""
    pm = [m for m in modes if m in SCALE]
    h = ['<!DOCTYPE html><meta charset="utf-8"><title>LSL1 graphics</title>',
         '<style>body{font:14px sans-serif;background:#333;color:#eee}'
         'img{image-rendering:pixelated;margin:2px;background:#777}'
         'td{vertical-align:top;padding:4px}</style>',
         '<h1>Leisure Suit Larry 1 graphics</h1><p>Made by extract_graphics.py from your own game files. '
         'Pictures are shown at the size each driver draws them.</p><h2>Pictures</h2><table>',
         '<tr><th></th>' + ''.join('<th>%s</th>' % m for m in pm) + '<th>priority</th></tr>']
    for n in pics:
        row = '<tr><td>%d</td>' % n
        for m in pm:
            row += '<td><img src="pictures/%s/pic%03d.png" width="320"></td>' % (m, n)
        if 'native' in modes:
            row += '<td><img src="pictures/native/pic%03d_priority.png" width="320"></td>' % n
        h.append(row + '</tr>')
    h.append('</table><h2>Views</h2><p>One row per loop. See views/views.txt for sizes.</p>')
    vm = 'ega' if 'ega' in modes else (pm[0] if pm else None)
    if vm:
        for n in views:
            h.append('<div>view %d<br><img src="views/%s/view%03d.png" style="zoom:2"></div>' % (n, vm, n))
    with open(os.path.join(out, 'index.html'), 'w') as f:
        f.write('\n'.join(h) + '\n')


def parse_range(s, existing):
    """'1,5-9' -> the numbers in that list that exist in the directory."""
    if not s:
        return sorted(existing)
    out = []
    for part in s.split(','):
        if '-' in part:
            a, b = part.split('-'); out += range(int(a), int(b) + 1)
        else:
            out.append(int(part))
    return [i for i in out if i in existing]


ALL_MODES = ['native', 'ega', 'cga_rgb', 'cga_comp', 'hercules']


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--game', default=os.path.join(here, '..', 'Game_Files', 'Game'))
    ap.add_argument('--out', default=os.path.join(here, '..', 'extracted', 'graphics'))
    ap.add_argument('--modes', default=','.join(ALL_MODES),
                    help='comma list of: ' + ', '.join(ALL_MODES + ['cga_comp_mono']))
    ap.add_argument('--pics', help='picture numbers, e.g. 1,5-9 (default all)')
    ap.add_argument('--views', help='view numbers, e.g. 0-10 (default all)')
    ap.add_argument('--cels', action='store_true', help='also save every cel as its own PNG (native only)')
    a = ap.parse_args()
    modes = a.modes.split(',')

    t = DriverTables(a.game)

    # ---- pictures
    picdir = load_dir(a.game, 'picture')
    npic = 0
    pics_done = []
    for n in parse_range(a.pics, picdir):
        pics_done.append(n)
        p = Picture(read_resource(a.game, 'picture', n, picdir), t)
        npic += 1
        for m, w, h, pix, pal in render_modes(PIC_W, PIC_H, p.vis, t, False, modes):
            d = os.path.join(a.out, 'pictures', m); os.makedirs(d, exist_ok=True)
            write_png(os.path.join(d, 'pic%03d.png' % n), w, h, pix, pal)
        if 'native' in modes:
            d = os.path.join(a.out, 'pictures', 'native')
            write_png(os.path.join(d, 'pic%03d_priority.png' % n), PIC_W, PIC_H, p.pri, EGA)

    # ---- views
    viewdir = load_dir(a.game, 'view')
    index = {}
    txt = []
    nview = 0
    for n in parse_range(a.views, viewdir):
        v = parse_view(read_resource(a.game, 'view', n, viewdir))
        nview += 1
        # Lay out a sheet in AGI pixels: one row per loop, 1-pixel gaps.
        gap = 1
        sw = max([sum(c['w'] for c in l['cels']) + gap * (len(l['cels']) + 1) for l in v['loops']] + [1])
        sh = sum(max([c['h'] for c in l['cels']] + [0]) + gap for l in v['loops']) + gap
        info = {'vol': viewdir[n][0], 'offset': viewdir[n][1], 'description': v['description'],
                'header': v['unknown_header'], 'loops': []}
        txt.append('view %3d: %d loop(s)%s' % (n, len(v['loops']),
                   ('  "%s"' % v['description'].replace('\n', ' ')) if v['description'] else ''))
        places = []
        y = gap
        for ln, l in enumerate(v['loops']):
            x = gap
            li = []
            for cn, c in enumerate(l['cels']):
                places.append((ln, cn, c, x, y))
                li.append({'x': x, 'y': y, 'w': c['w'], 'h': c['h'], 'transparent': c['key'],
                           'mirrored': c['mirrored']})
                x += c['w'] + gap
            txt.append('    loop %d: %s' % (ln, ' '.join('%dx%d%s' % (c['w'], c['h'], 'm' if c['mirrored'] else '')
                                                       for c in l['cels'])))
            info['loops'].append(li)
            y += max([c['h'] for c in l['cels']] + [0]) + gap
        index[n] = info
        for m in modes:
            if m not in SCALE:
                continue
            sx, sy = SCALE[m]
            state, sheet, pal = {}, None, None
            for ln, cn, c, x, y in places:
                w, h, pix, pal = cel_image(c, m, t, state)
                blank = len(pal) - 1
                if sheet is None:
                    sheet = bytearray([blank] * (sw * sx * sh * sy))
                W = sw * sx
                for cy in range(h):
                    for cx in range(w):
                        p = pix[cy * w + cx]
                        if p != blank:
                            sheet[(y * sy + cy) * W + x * sx + cx] = p
                if a.cels and m == 'native':
                    d = os.path.join(a.out, 'views', 'cels', 'view%03d' % n); os.makedirs(d, exist_ok=True)
                    write_png(os.path.join(d, 'loop%d_cel%d.png' % (ln, cn)), w, h, pix, pal, transparent=blank)
            if sheet is None:
                continue
            d = os.path.join(a.out, 'views', m); os.makedirs(d, exist_ok=True)
            write_png(os.path.join(d, 'view%03d.png' % n), sw * sx, sh * sy, sheet, pal, transparent=len(pal) - 1)

    d = os.path.join(a.out, 'views'); os.makedirs(d, exist_ok=True)
    with open(os.path.join(d, 'views.json'), 'w') as f:
        json.dump(index, f, indent=1)
    with open(os.path.join(d, 'views.txt'), 'w') as f:
        f.write('Views in this copy of the game. Cel sizes are WxH in AGI pixels\n'
                '(each is 2 screen pixels wide). "m" = drawn mirrored from another loop.\n\n')
        f.write('\n'.join(txt) + '\n')
    write_gallery(a.out, modes, pics_done, sorted(index))
    print('Saved %d pictures and %d views to %s (modes: %s)' % (npic, nview, os.path.abspath(a.out), ', '.join(modes)))


if __name__ == '__main__':
    main()
