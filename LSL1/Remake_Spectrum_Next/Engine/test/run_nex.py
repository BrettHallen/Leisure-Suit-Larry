#!/usr/bin/env python3
"""
Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen
Original game by Al Lowe (Sierra On-Line)

run_nex.py: the checks without a Next. Loads LSL1VIEW.NEX (the viewer) and
LSL1.NEX (the game) as NextZXOS does and runs them on a Z80 emulator (pip install z80), with a model of the Next around
it (the MMU, the NEXTREG instruction, Layer 2 and its palette, the keyboard
and esxDOS's file calls on build/sd/LSL1). It is the Lemmings remake's model
(Remake_Spectrum_Next/Viewer/test/run_nex.py there), cut down to what this
program uses so far; it grows with the program.

The checks:
  1. the program starts, loads INDEX.BIN and RES.BIN and reaches its main
     loop without a red border (any failure message makes the border red)
  2. the pages it loaded are byte for byte RES.BIN
  3. the pictures: each one drawn by the program (pic_draw) into its screen
     buffer must be, byte for byte, the visual and priority screens that
     Original_IBM/tools/extract_graphics.py draws from the same bytes (the
     Python port of the PC's picture code, checked against the real
     interpreter in DOSBox). Then the same with made-up pictures that use
     the pen (LSL1's own never do): every size, circle and square, solid
     and splattered, near the edges too
  4. the picture viewer's keys (P, O, Space) and screenshots in build/shots
     (the ROM's letters are stood in for by a font drawn here: the model
     has no ROM)
  5. the views: every cel of every loop of every view, drawn by the program
     (view_open, loop_open, draw_cel_mid) into the screen buffer, must be
     extract_graphics.py's cel (mirrored ones flipped) on the background
     colour, byte for byte, and the rest of the buffer untouched
  6. the view viewer's keys (V, P, A, M, B, Space), its animation, and
     screenshots

Usage: python3 run_nex.py [BUILD-FOLDER]   (needs pip install z80 pillow)
"""
import struct
import time
import sys
from pathlib import Path

import z80

HERE = Path(__file__).resolve().parent
ORIG_TOOLS = HERE.parent.parent.parent / "Original_IBM" / "tools"
ORDER = [5, 2, 0, 1, 3, 4] + list(range(6, 112))
PAGE = 8192
ROM = 0xFF
CPU_HZ = 28_000_000
T_LINE = CPU_HZ // 50 // 312            # T-states a video line (50 Hz, 312 lines)
SENTINEL = 0x7FF0
IRQ_REGS = ["af", "bc", "de", "hl", "ix", "iy", "alt_af", "alt_bc", "alt_de", "alt_hl", "pc"]
BUDGET = 4096                          # T-states between checks
OVERLAY_PAGES = (6, 7, 8, 9)                  # pages for overlays (src/ovl.asm)
RES_PAGE = 34                          # (as defs.asm)
BUF_PAGE = 28
BUF_W, BUF_H = 160, 168
PIC_TOP = 36

KEYMAP = {"CAPS": (0xFE, 0), "ENTER": (0xBF, 0), "SPACE": (0x7F, 0), "SYM": (0x7F, 1)}
for row, keys in ((0xFE, "?ZXCV"), (0xFD, "ASDFG"), (0xFB, "QWERT"), (0xF7, "12345"),
                  (0xEF, "09876"), (0xDF, "POIUY"), (0xBF, "?LKJH"), (0x7F, "??MNB")):
    for bit, k in enumerate(keys):
        if k != "?":
            KEYMAP[k] = (row, bit)


def load_map(path):
    labels = {}
    for line in Path(path).read_text().splitlines():
        if ":" in line:
            a, n = line.split(":", 1)
            labels[n.strip().lstrip(".")] = int(a, 16)
    return labels


def rom_font_page():
    """ROM page 1 (2000h-3FFFh) with letters 32-127 at 3D00h, 8 bytes each,
    in columns 1-6 as the ROM's: drawn from DejaVu Sans Mono"""
    page = bytearray(PAGE)
    try:
        from PIL import Image, ImageDraw, ImageFont
        font = ImageFont.truetype("DejaVuSansMono.ttf", 8)
    except (ImportError, OSError):
        return bytes(page)
    for c in range(32, 128):
        im = Image.new("L", (6, 8), 0)
        ImageDraw.Draw(im).text((0, -1), chr(c), fill=255, font=font)
        for y in range(8):
            v = 0
            for x in range(6):
                if im.getpixel((x, y)) > 100:
                    v |= 0x40 >> x
            page[0x1D00 + (c - 32) * 8 + y] = v
    return bytes(page)


class Next:
    def __init__(self, nex, labels, sd):
        self.L = labels
        self.sd = Path(sd)
        d = Path(nex).read_bytes()
        assert d[:4] == b"Next" and d[4:8] == b"V1.2", "not a V1.2 .nex"
        sp, pc = struct.unpack_from("<HH", d, 12)
        self.pages = {p: bytearray(PAGE) for p in range(224)}
        o = 512
        for b in ORDER:
            if d[18 + b]:
                self.pages[2 * b][:] = d[o:o + PAGE]
                self.pages[2 * b + 1][:] = d[o + PAGE:o + 2 * PAGE]
                o += 2 * PAGE
        assert o == len(d), "the file's length doesn't match its banks"
        self.rom = [bytes(PAGE), rom_font_page()]
        self.m = z80.Z80Machine()
        self.mmu = [ROM, ROM, 10, 11, 4, 5, 0, 1]     # as the .nex loader leaves it
        for s in range(8):
            self._load(s)
        self.m.pc, self.m.sp = pc, sp
        self.m.memory[labels["irq_allow"]] = 0          # (no interrupts here, but see irq_ticks below)
        self.irq_hz = 0                                 # 60: run irq_tick 60 times a model second, where it stops
        self.irq_next, self.irqs = 0, 0
        self.reg = {0x12: 9, 0x43: 0, 0x70: 0}
        self.reg.update({0x50 + s: p for s, p in enumerate(self.mmu)})
        self.saves = None                               # (a folder for what the game writes: lockstep.py)
        self.sel = 0
        self.t = 0
        self.clip, self.clip_i = [0, 255, 0, 191], 0
        self.pal = [0] * 256
        self.pal_i, self.pal_half = 0, None
        self.files, self.next_handle, self.calls = {}, 1, 0
        self.port_7ffd = self.port_1ffd = 0
        self.ay = [[0] * 16, [0] * 16]                  # TurboSound: AY 1, AY 2's registers
        self.ay_chip, self.ay_sel, self.ay_log = 0, 0, None
        self.l2_on = False
        self.border = 0
        self.keys = set()
        self.frames = 0
        self.m.set_input_callback(self.port_in)
        self.m.set_output_callback(self.port_out)
        mem = bytes(self.m.memory[0x8000:labels["code_end"]])
        self.nextregs = {0x8000 + i for i in range(len(mem) - 1)
                         if mem[i] == 0xED and mem[i + 1] in (0x91, 0x92)}
        for p in OVERLAY_PAGES:                         # (they run in slot 0: src/ovl.asm)
            ov = self.pages[p]
            self.nextregs |= {i for i in range(16, PAGE - 1)
                              if ov[i] == 0xED and ov[i + 1] in (0x91, 0x92)}
        for a in self.nextregs | {0x0008, labels["idle"], labels["frame_done"], labels["keys_scan"], SENTINEL}:
            self.m.set_breakpoint(a)

    # ---- memory
    def _load(self, s):
        p = self.mmu[s]
        if p == ROM:
            self.m.memory[s * PAGE:(s + 1) * PAGE] = self.rom[s] if s < 2 else bytes(PAGE)
        else:
            self.m.memory[s * PAGE:(s + 1) * PAGE] = bytes(self.pages[p])

    def _save(self, s):
        p = self.mmu[s]
        if p != ROM:
            self.pages[p][:] = bytes(self.m.memory[s * PAGE:(s + 1) * PAGE])

    def remap(self, s, p):
        self._save(s)
        for s2 in range(8):
            if s2 != s and self.mmu[s2] == p:
                self._save(s2)
        self.mmu[s] = p
        self._load(s)

    def page(self, p):
        for s in range(8):
            if self.mmu[s] == p:
                self._save(s)
        return self.pages[p]

    def set_page(self, p, data):
        """page p's contents (and the slot it is in, if any)"""
        self.page(p)
        self.pages[p][:] = data
        for s in range(8):
            if self.mmu[s] == p:
                self._load(s)

    # ---- the Next registers
    def nextreg(self, r, v):
        self.reg[r] = v
        if 0x50 <= r <= 0x57:
            self.remap(r - 0x50, v)
        elif r == 0x1C and v & 1:
            self.clip_i = 0
        elif r == 0x18:
            self.clip[self.clip_i & 3] = v
            self.clip_i += 1
        elif r == 0x40:
            self.pal_i, self.pal_half = v, None
        elif r == 0x44:
            if self.pal_half is None:
                self.pal_half = v
            else:
                if (self.reg[0x43] >> 4) & 7 == 1:
                    self.pal[self.pal_i & 255] = (self.pal_half << 1) | (v & 1)
                self.pal_i += 1
                self.pal_half = None

    def port_in(self, port):
        if port == 0x253B:
            if self.sel in (0x1E, 0x1F):    # the video line the beam is on
                line = (self.t // T_LINE) % 312
                return line >> 8 if self.sel == 0x1E else line & 0xFF
            return self.reg.get(self.sel, 0)
        if port & 0xFF == 0xFE:
            v = 0xFF
            hi = port >> 8
            for k in self.keys:
                row, bit = KEYMAP[k]
                if not hi & (~row & 0xFF):
                    v &= ~(1 << bit)
            return v & 0xFF
        return 0xFF

    def port_out(self, port, v):
        if port == 0x243B:
            self.sel = v
        elif port == 0x253B:
            self.nextreg(self.sel, v)
        elif port == 0x123B:
            if not v & 0x10:
                self.l2_on = bool(v & 2)
        elif port == 0x7FFD:
            self.port_7ffd = v
        elif port == 0x1FFD:
            self.port_1ffd = v
        elif port == 0xFFFD:
            if v >= 0xFC:
                self.ay_chip = 0 if v & 3 == 3 else 1
            else:
                self.ay_sel = v & 15
        elif port == 0xBFFD:
            self.ay[self.ay_chip][self.ay_sel] = v
            if self.ay_log is not None:
                self.ay_log.append((self.ay_chip, self.ay_sel, v))
        elif port & 0xFF == 0xFE:
            self.border = v & 7

    # ---- esxDOS
    def esxdos(self):
        m = self.m
        ret = m.memory[m.sp] | m.memory[(m.sp + 1) & 0xFFFF] << 8
        m.sp = (m.sp + 2) & 0xFFFF
        code = m.memory[ret]
        m.pc = (ret + 1) & 0xFFFF
        assert self.port_7ffd & 0x10 and self.port_1ffd & 0x04, "esxDOS needs the 48K BASIC ROM paged in"
        assert self.mmu[:4] == [ROM, ROM, 10, 11], f"esxDOS calls with the memory {self.mmu}"
        assert not m.iff1, "interrupts off during file calls"
        self.calls += 1
        fail = True
        if code == 0x9A:                # F_OPEN: A drive, IX name, B mode
            path = self.esx_path(self.esx_name())
            assert m.a == ord("*"), "open on the current drive"
            mode = m.b
            if mode == 0x01:
                if path.is_file():
                    self.files[self.next_handle] = [bytearray(path.read_bytes()), 0, path, False]
                    m.a = self.next_handle
                    self.next_handle += 1
                    fail = False
                else:
                    m.a = 5
            else:
                assert mode == 0x0E, f"open mode {mode:02X}h not modelled"
                if path.parent.is_dir():
                    self.files[self.next_handle] = [bytearray(), 0, path, True]
                    m.a = self.next_handle
                    self.next_handle += 1
                    fail = False
                else:
                    m.a = 5
        elif code == 0x9D:              # F_READ: A handle, IX address, BC count
            f = self.files[m.a]
            n = min(m.bc, len(f[0]) - f[1])
            assert m.ix >= 0x4000 and m.ix + n <= 0x10000
            m.memory[m.ix:m.ix + n] = bytes(f[0][f[1]:f[1] + n])
            f[1] += n
            m.bc = n
            self.t += n * 20
            fail = False
        elif code == 0x9E:              # F_WRITE: A handle, IX address, BC count
            f = self.files[m.a]
            assert f[3] and m.ix >= 0x4000 and m.ix + m.bc <= 0x10000
            f[0] += bytes(m.memory[m.ix:m.ix + m.bc])
            self.t += m.bc * 20
            fail = False
        elif code == 0x9B:              # F_CLOSE
            f = self.files.pop(m.a)
            if f and f[3]:
                f[2].write_bytes(bytes(f[0]))
            fail = False
        elif code == 0xA1:              # F_FSTAT: A handle, IX 11 bytes
            f = self.files[m.a]
            st = f[2].stat()
            t = time.localtime(st.st_mtime)
            date = ((t.tm_year - 1980) << 9) | (t.tm_mon << 5) | t.tm_mday
            tod = (t.tm_hour << 11) | (t.tm_min << 5) | (t.tm_sec // 2)
            m.memory[m.ix:m.ix + 11] = struct.pack("<BBBHHI", ord("C"), 0, 0x20, tod, date, len(f[0]))
            fail = False
        elif code == 0xA3:              # F_OPENDIR: A drive, IX name, B mode
            assert m.b == 0, "F_OPENDIR mode"
            path = self.esx_path(self.esx_name())
            if path.is_dir():
                self.files[self.next_handle] = None
                m.a = self.next_handle
                self.next_handle += 1
                fail = False
            else:
                m.a = 5
        elif code == 0xAA:              # F_MKDIR: A drive, IX name
            path = self.esx_path(self.esx_name())
            if not path.exists():
                path.mkdir()
                fail = False
            else:
                m.a = 18
        elif code == 0xAD:              # F_UNLINK: A drive, IX name
            path = self.esx_path(self.esx_name())
            if path.is_file():
                path.unlink()
                fail = False
        else:
            raise AssertionError(f"esxDOS call {code:02X}h not modelled")
        m.f = (m.f | 1) if fail else (m.f & ~1)

    def esx_name(self):
        m, a, name = self.m, self.m.ix, bytearray()
        while m.memory[a]:
            name.append(m.memory[a])
            a += 1
        return name.decode()

    def esx_path(self, name):
        """a name from the program: in the saves folder if there is one and
        it isn't one of the game's own files, else beside the NEX"""
        if self.saves and name.upper() not in ("RES.BIN", "INDEX.BIN", "LSLCONV.TXT"):
            return Path(self.saves) / name
        return self.sd / name

    def call(self, addr, a=None):
        """a routine, as if called, interrupts off; returns when it does"""
        m = self.m
        pc = m.pc
        if a is not None:
            m.a = a
        m.sp = (m.sp - 2) & 0xFFFF
        m.memory[m.sp] = SENTINEL & 0xFF
        m.memory[(m.sp + 1) & 0xFFFF] = SENTINEL >> 8
        m.pc = addr
        self.run()
        m.pc = pc

    def press(self, *names):
        """keys held until the program has seen them (two rounds of its main
        loop), then let go until it has seen that"""
        self.keys = set(names)
        f = self.frames
        self.run(until=lambda: self.frames >= f + 2)
        self.keys = set()
        f = self.frames
        self.run(until=lambda: self.frames >= f + 2)

    def buffer(self):
        """the AGI screen buffer: 160x168, visual in bits 0-3, priority 4-7"""
        return b"".join(bytes(self.page(BUF_PAGE + k)) for k in range(4))[:BUF_W * BUF_H]

    def byte(self, label):
        return self.m.memory[self.L[label]]

    # ---- running
    def ret(self):
        m = self.m
        m.pc = m.memory[m.sp] | m.memory[(m.sp + 1) & 0xFFFF] << 8
        m.sp = (m.sp + 2) & 0xFFFF

    def run(self, seconds=None, until=None):
        """run for `seconds` more of the model's clock, or until() is true (checked at each stop)"""
        m = self.m
        L = self.L
        end = None if seconds is None else self.t + int(seconds * CPU_HZ)
        while True:
            if end is not None and self.t >= end:
                return
            if until and until():
                return
            assert not m.iff1 or self.irq_hz, "interrupts on: only irq_tick is modelled (irq_hz)"
            budget = BUDGET if end is None else max(1, min(BUDGET, end - self.t))
            m.ticks_to_stop = budget
            ev = m.run()
            self.t += budget - m.ticks_to_stop
            if self.irq_hz and m.iff1 and self.t >= self.irq_next:
                self.interrupt()
            if not ev & 1:
                continue
            pc = m.pc
            if pc < 0x2000 and not (pc == 0x0008 and self.mmu[0] == ROM or
                                    pc in self.nextregs and m.memory[pc] == 0xED and m.memory[pc + 1] in (0x91, 0x92)):
                self.step_over(pc)              # (a stop meant for another overlay, or for the ROM)
                continue
            if pc in self.nextregs:
                op = m.memory[pc + 1]
                if op == 0x91:
                    self.nextreg(m.memory[pc + 2], m.memory[pc + 3])
                    m.pc = pc + 4
                    self.t += 20
                else:
                    self.nextreg(m.memory[pc + 2], m.a)
                    m.pc = pc + 3
                    self.t += 17
            elif pc == 0x0008:
                self.esxdos()
            elif pc == L["idle"]:
                if self.irq_hz and m.iff1:          # (waiting for the next interrupt: it comes)
                    self.t = max(self.t, self.irq_next)
                self.ret()
            elif pc == L["frame_done"]:
                self.frames += 1
                self.ret()
            elif pc == L["keys_scan"]:
                if self.irq_hz:                     # (with interrupts host_wait reads the keys once a tick, not at frame_done)
                    self.frames += 1
                self.step_over(pc)
            elif pc == SENTINEL:
                return
            else:
                raise AssertionError(f"stopped at {pc:04X}")

    def interrupt(self):
        """the CTC's interrupt, as far as it matters: a 60 Hz tick (irq_tick),
        wherever the program was (between two slices of the run), with the
        registers it had kept"""
        m = self.m
        self.irq_next += CPU_HZ // self.irq_hz
        regs = [getattr(m, r) for r in IRQ_REGS]
        m.iff1 = m.iff2 = 0
        self.irqs += 1
        self.call(self.L["irq_tick"])
        for r, v in zip(IRQ_REGS, regs):
            setattr(m, r, v)
        m.iff1 = m.iff2 = 1

    def step_over(self, pc):
        """one instruction at a breakpoint that isn't one here"""
        m = self.m
        m.clear_breakpoint(pc)
        m.ticks_to_stop = 1
        m.run()
        self.t += 1 - m.ticks_to_stop
        m.set_breakpoint(pc)

    # ---- the screen
    def screen(self):
        """Layer 2's 320x256 as RGB (the Next's 9-bit colours)"""
        assert self.l2_on and (self.reg[0x70] >> 4) & 3 == 1 and self.clip == [0, 159, 0, 255], "Layer 2's set-up"
        bank = self.reg[0x12]
        data = b"".join(bytes(self.page(2 * bank + k)) for k in range(10))
        cols = []
        for c in self.pal:
            r, g, b = c >> 6, (c >> 3) & 7, c & 7
            cols.append(bytes(((r * 255 + 3) // 7, (g * 255 + 3) // 7, (b * 255 + 3) // 7)))
        rgb = bytearray(320 * 256 * 3)
        for x in range(320):
            col = data[x * 256:(x + 1) * 256]
            for y in range(256):
                o = (y * 320 + x) * 3
                rgb[o:o + 3] = cols[col[y]]
        return bytes(rgb)

    def shot(self, path):
        from PIL import Image
        Image.frombytes("RGB", (320, 256), self.screen()).resize((640, 512), Image.NEAREST).save(path)


class AyRef:
    """what chip_out (src/sound.asm) should leave in the AYs for the bytes so
    far: tones 0-2 on AY 1's A, B, C, the noise on AY 2's channel A"""
    VOLS = [15, 14, 13, 11, 10, 10, 9, 8, 8, 7, 6, 6, 5, 4, 4, 0]

    def __init__(self):
        self.ay = [[0] * 16, [0] * 16]
        self.ay[0][7], self.ay[1][7] = 0x38, 0x37
        self.div, self.reg, self.noise = [0, 0, 0], 0, 0

    @staticmethod
    def period(d):
        d = d or 1024
        return d - (d * 23 >> 10)

    def tone(self, v):
        p = self.period(self.div[v])
        self.ay[0][2 * v], self.ay[0][2 * v + 1] = p & 255, p >> 8
        if v == 2 and self.noise & 3 == 3:
            self.noise_out()

    def noise_out(self):
        rr = self.noise & 3
        p = self.period(self.div[2] if rr == 3 else 16 << rr)
        if self.noise & 4:
            self.ay[1][6], self.ay[1][7] = min(p, 31), 0x37
        else:
            t = min(p * 16, 0xFFF)
            self.ay[1][0], self.ay[1][1], self.ay[1][7] = t & 255, t >> 8, 0x3E

    def byte(self, b):
        if b & 0x80:
            self.reg = (b >> 4) & 7
            v = self.reg >> 1
            if self.reg & 1:
                if v == 3:
                    self.ay[1][8] = self.VOLS[b & 15]
                else:
                    self.ay[0][8 + v] = self.VOLS[b & 15]
            elif v == 3:
                self.noise = b & 7
                self.noise_out()
            else:
                self.div[v] = (self.div[v] & 0x3F0) | (b & 15)
                self.tone(v)
        elif not self.reg & 1 and self.reg >> 1 != 3:
            v = self.reg >> 1
            self.div[v] = (self.div[v] & 15) | ((b & 0x3F) << 4)
            self.tone(v)


def started(build, L):
    """the viewer (LSL1VIEW.NEX), run to its main loop (waiting for a key)"""
    sd = build / "sd" / "LSL1"
    nx = Next(build / "LSL1VIEW.NEX", L, sd)
    f = nx.frames
    nx.run(until=lambda: nx.frames >= f + 2)
    return nx


def step0(nx, build):
    assert nx.border == 0, "the border is red: the program met a problem (see the screenshot)"
    print(f"1. started and reached its main loop in {nx.t / CPU_HZ:.2f} s of the model's time, "
          f"{nx.calls} file calls")
    res = (build / "sd" / "LSL1" / "RES.BIN").read_bytes()
    pages = len(res) // PAGE
    got = b"".join(bytes(nx.page(RES_PAGE + k)) for k in range(pages))
    assert got == res, "the pages loaded aren't RES.BIN"
    print(f"2. RES.BIN's {pages} pages are in pages {RES_PAGE}-{RES_PAGE + pages - 1}, byte for byte")
    font = resources(build).get((4, 3))
    if font:
        a = nx.L["font"]
        assert bytes(nx.m.memory[a:a + 1024]) == font, "the IBM font's letters aren't the program's"
        print("   the IBM font's letters 0-127 are the program's")
    else:
        print("   (no IBM font: the Next ROM's letters stand in)")


def resources(build):
    """{(type, number): bytes} from INDEX.BIN and RES.BIN"""
    sd = build / "sd" / "LSL1"
    idx, res = (sd / "INDEX.BIN").read_bytes(), (sd / "RES.BIN").read_bytes()
    out = {}
    for t in range(5):
        for n in range(256):
            p, o, ln = struct.unpack_from("<BHH", idx, 0x100 + (t * 256 + n) * 5)
            if p != 0xFF:
                out[t, n] = res[p * PAGE + o:p * PAGE + o + ln]
    return out


class PenTables:
    """the tables extract_graphics.Picture needs, from lslconv's pen file"""
    def __init__(self, pens):
        self.bin_list = [0x8000 >> i for i in range(16)]
        self.circles, o = [], 0
        for size in range(8):
            n = 2 * size + 1
            self.circles.append(list(struct.unpack_from(f"<{n}H", pens, o)))
            o += 2 * n


def compare_picture(nx, eg, tables, data, what):
    """draw `data` with the program and with extract_graphics: the same?"""
    t = nx.t
    nx.call(nx.L["pic_draw"], a=what)
    nx.draw_times.append((nx.t - t) / CPU_HZ)
    ref = eg.Picture(data, tables)
    buf = nx.buffer()
    vis = bytes(b & 15 for b in buf)
    pri = bytes(b >> 4 for b in buf)
    bad = [i for i in range(BUF_W * BUF_H) if vis[i] != ref.vis[i] or pri[i] != ref.pri[i]]
    assert nx.byte("fill_lost") == 0, f"{what}: the fill's stack ran out"
    if bad:
        i = bad[0]
        raise AssertionError(f"{what}: {len(bad)} pixels differ, the first at ({i % BUF_W}, {i // BUF_W}): "
                             f"visual {vis[i]} not {ref.vis[i]}, priority {pri[i]} not {ref.pri[i]}")


def pen_pictures():
    """made-up pictures that use the pen (F9, FA) every way it can be used"""
    pics = []
    for code in range(0x40):
        if code & 0x08:
            continue
        d = bytearray([0xF0, (code * 5) % 15, 0xF2, 9 + code % 6, 0xF9, code, 0xFA])
        for i, (x, y) in enumerate([(0, 0), (159, 167), (80, 84), (3, 160), (157, 2), (200, 230), (40, 100)]):
            if code & 0x20:
                d.append((i * 37 + code) % 0xF0)
            d += bytes([x, y])
        d += bytes([0xF1, 0xFA])            # priority only, then both off
        if code & 0x20:
            d.append(0x11)
        d += bytes([60, 60, 0xF3, 0xFF])
        pics.append(bytes(d))
    return pics


def step1(nx, build):
    sys.path.insert(0, str(ORIG_TOOLS))
    import extract_graphics as eg
    res = resources(build)
    tables = PenTables(res[4, 2])
    pics = sorted(n for t, n in res if t == 1)
    nx.draw_times = []
    for n in pics:
        compare_picture(nx, eg, tables, res[1, n], n)
    ts = nx.draw_times
    print(f"3. all {len(pics)} pictures: visual and priority screens byte for byte as extract_graphics.py's")
    print(f"   drawing one takes {min(ts) * 1000:.0f}-{max(ts) * 1000:.0f} ms at 28 MHz "
          f"(average {sum(ts) / len(ts) * 1000:.0f} ms)")
    # the pen: made-up pictures put where picture 0's bytes are (the program
    # reads RES.BIN's copy in the model's memory)
    keep = bytes(nx.page(16))
    p, o, ln = struct.unpack_from("<BHH", keep, 0x100 + (1 * 256 + pics[0]) * 5)
    room = bytearray()
    for k in range(2):
        room += nx.page(RES_PAGE + p + k)
    pens = pen_pictures()
    for i, d in enumerate(pens):
        assert o + len(d) <= 2 * PAGE
        idx2 = bytearray(keep)
        struct.pack_into("<H", idx2, 0x100 + (1 * 256 + pics[0]) * 5 + 3, len(d))
        nx.set_page(16, idx2)
        new = bytes(room[:o]) + d + bytes(room[o + len(d):])
        for k in range(2):
            nx.set_page(RES_PAGE + p + k, new[k * PAGE:(k + 1) * PAGE])
        try:
            compare_picture(nx, eg, tables, d, pics[0])
        except AssertionError as e:
            raise AssertionError(f"pen picture {i} ({d.hex()}): {e}")
    for k in range(2):
        nx.set_page(RES_PAGE + p + k, room[k * PAGE:(k + 1) * PAGE])
    nx.set_page(16, keep)
    print(f"   and {len(pens)} made-up pictures using the pen (every size and kind), the same")


def step1_keys(nx, build):
    shots = build / "shots"
    shots.mkdir(exist_ok=True)
    from PIL import Image
    def shot(name):
        Image.frombytes("RGB", (320, 256), nx.screen()).resize((640, 512), Image.NEAREST).save(shots / name)
    assert nx.byte("view_idx") == 0 and nx.byte("view_pri") == 0
    shot("pic_first.png")
    nx.press("P")
    assert nx.byte("view_idx") == 1, "P: the next picture"
    nx.press("SPACE")
    assert nx.byte("view_pri") == 1, "Space: the priority screen"
    shot("pic_second_priority.png")
    nx.press("SPACE")
    nx.press("O")
    nx.press("O")
    assert nx.byte("view_idx") == nx.byte("pic_count") - 1, "O from the first: the last"
    # the screen's picture must be the buffer's, each pixel two wide
    scr = nx.screen()
    buf = nx.buffer()
    for y in range(0, BUF_H, 7):
        for x in range(0, BUF_W, 3):
            c = nx.pal[buf[y * BUF_W + x] & 15]
            for dx in (0, 1):
                o = ((PIC_TOP + y) * 320 + 2 * x + dx) * 3
                r, g, b = c >> 6, (c >> 3) & 7, c & 7
                assert scr[o:o + 3] == bytes(((r * 255 + 3) // 7, (g * 255 + 3) // 7, (b * 255 + 3) // 7))
    shot("pic_last.png")
    for _ in range(8):                      # a room: picture 11 (the ninth)
        nx.press("P")
    shot(f"pic_{nx.byte('view_idx')}_visual.png")
    nx.press("SPACE")
    shot(f"pic_{nx.byte('view_idx')}_priority.png")
    print(f"4. the keys work; the screen shows the buffer; screenshots in {shots}")


def step2(nx, build):
    sys.path.insert(0, str(ORIG_TOOLS))
    import extract_graphics as eg
    L = nx.L
    res = resources(build)
    views = sorted(n for t, n in res if t == 2)
    cels = 0
    for v in views:
        ref = eg.parse_view(res[2, v])
        nx.call(L["view_open"], a=v)
        assert nx.byte("view_loops") == len(ref["loops"]), f"view {v}: loops"
        for ln, loop in enumerate(ref["loops"]):
            nx.call(L["loop_open"], a=ln)
            assert nx.byte("cel_count") == len(loop["cels"]), f"view {v} loop {ln}: cels"
            for cn, cel in enumerate(loop["cels"]):
                bg = (v + ln + cn) % 16
                nx.m.memory[L["cel_idx"]] = cn
                nx.call(L["draw_cel_mid"], a=bg)
                w, h = cel["w"], cel["h"]
                x0 = (BUF_W - w) // 2
                y0 = (BUF_H - h) // 2 if h <= BUF_H else 0
                want = bytearray([0x40 | bg] * (BUF_W * BUF_H))
                for y in range(h):
                    if y0 + y >= BUF_H:
                        break
                    for x in range(w):
                        c = cel["pix"][y * w + x]
                        if c != cel["key"]:
                            want[(y0 + y) * BUF_W + x0 + x] = 0x40 | c
                got = nx.buffer()
                if got != bytes(want):
                    i = next(i for i in range(len(got)) if got[i] != want[i])
                    raise AssertionError(f"view {v} loop {ln} cel {cn} ({w}x{h}, mirrored {cel['mirrored']}): "
                                         f"differs first at ({i % BUF_W}, {i // BUF_W}): {got[i]:02X} not {want[i]:02X}")
                cels += 1
    print(f"5. all {len(views)} views, {cels} cels: byte for byte as extract_graphics.py's")


def step2_keys(nx, build):
    shots = build / "shots"
    from PIL import Image
    def shot(name):
        Image.frombytes("RGB", (320, 256), nx.screen()).resize((640, 512), Image.NEAREST).save(shots / name)
    nx.press("V")
    assert nx.byte("view_mode") == 1, "V: the views"
    assert nx.byte("vv_idx") == 0 and nx.byte("cel_idx") == 0
    nx.run(until=lambda: nx.byte("cel_idx") == 1)        # the animation moves on by itself
    f = nx.frames
    nx.run(until=lambda: nx.byte("cel_idx") == 2)
    assert nx.frames - f == 5, f"a cel every 5 frames, not {nx.frames - f}"
    nx.press("SPACE")                                       # stopped
    c = nx.byte("cel_idx")
    nx.run(0.5)
    assert nx.byte("cel_idx") == c, "Space stops the animation"
    nx.press("M")
    assert nx.byte("cel_idx") == (c + 1) % nx.byte("cel_count"), "M: the next cel"
    for _ in range(3):
        nx.press("P")
    v = nx.byte("vv_idx")
    assert v == 3, "P: the next view"
    nx.press("A")
    assert nx.byte("loop_idx") == (1 if nx.byte("view_loops") > 1 else 0), "A: the next loop"
    nx.press("B")
    assert nx.byte("view_bg") == 8, "B: the next background colour"
    shot(f"view_{nx.byte('vv_idx')}.png")
    nx.press("O")
    nx.press("O")
    nx.press("O")
    nx.press("O")
    assert nx.byte("vv_idx") == nx.byte("view_count") - 1, "O from the first: the last"
    shot("view_last.png")
    nx.press("V")
    assert nx.byte("view_mode") == 0, "V: back to the pictures"
    print("6. the view viewer's keys and animation work; screenshots too")


def step6(nx):
    """chip_out (src/sound.asm): every kind of byte for the Tandy's chip, and
    the AYs after each as AyRef says (lockstep.py --sound checks the bytes
    against the original's)"""
    import random
    rnd = random.Random(6)
    ref = AyRef()
    ref.ay = [list(r) for r in nx.ay]     # (the viewer didn't set the AYs up: as they are)
    stream = [0x80, 0x00, 0x8F, 0x3F, 0xA5, 0x12, 0xC0, 0x00, 0xCA, 0x2B, 0x9F, 0x90, 0xB7, 0xD3, 0xFF, 0xF0,
              0xE0, 0xE1, 0xE2, 0xE4, 0xE5, 0xE6, 0xE3, 0xE7, 0xC1, 0x05, 0x00, 0x13, 0x2A]
    stream += [rnd.randrange(256) for _ in range(3000)]
    for i, b in enumerate(stream):
        nx.call(nx.L["chip_out"], a=b)
        ref.byte(b)
        assert nx.ay == ref.ay, "chip_out: byte %d (%02Xh): AYs %s, should be %s" % (i, b, nx.ay, ref.ay)
    print("7. chip_out: %d bytes for the Tandy's chip, the AYs right after each" % len(stream))


def game_starts(build):
    """LSL1.NEX (no viewer in it) goes straight into the game: the title"""
    L = load_map(build / "main.map")
    assert "viewer" not in L, "LSL1.NEX has the viewer in it"
    nx = Next(build / "LSL1.NEX", L, build / "sd" / "LSL1")
    nx.run(seconds=4)
    m = nx.m.memory
    assert m[L["agi_error"]] == 0 and m[0x6900] == 1, "the game didn't reach the title (error %d, room %d)" % (
        m[L["agi_error"]], m[0x6900])
    nx.shot(build / "shots" / "game_title.png")
    print("8. LSL1.NEX starts the game: the title (room 1), build/shots/game_title.png")


def main():
    build = Path(sys.argv[1]) if len(sys.argv) > 1 else HERE.parent / "build"
    L = load_map(build / "viewer.map")
    nx = started(build, L)
    step0(nx, build)
    step1(nx, build)
    step1_keys(nx, build)
    step2(nx, build)
    step2_keys(nx, build)
    step6(nx)
    game_starts(build)
    print("all checks passed")


if __name__ == "__main__":
    main()
