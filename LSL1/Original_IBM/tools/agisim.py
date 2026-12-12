#!/usr/bin/env python3
"""Run the real 1987 Leisure Suit Larry interpreter headless, as a reference.

TL;DR
  pip install unicorn
  cd LSL1/Original_IBM/tools
  python3 agisim.py --selftest              # boots, title, age check: all "ok"?
  python3 agisim.py --cycles 200            # boot and run 200 game cycles
  python3 agisim.py --keys "{wait 100}{enter}{wait 10}{enter}" --dump ../extracted/sim

This is the test oracle for the desktop remake, like lemsim.py was for
Lemmings. It runs the unchanged loader (LL.COM) and interpreter (AGI) from
your own Game_Files/Game folder on an emulated 8086 (Unicorn), with just enough
DOS and BIOS to keep them happy:

  * DOS (int 21h): files in the game folder, memory blocks, vectors, clock.
    Saved games go to a scratch folder, never into the game folder.
  * BIOS: video calls (int 10h; text is copied into a 40x25 text screen),
    keyboard (int 16h, fed through port 60h and int 9), equipment, and a
    clock that starts at 0, so every run is the same.
  * Time passes only while the interpreter waits: in its wait for the
    next cycle (so each cycle gets exactly v10 twentieths of a second), and
    in the loops that wait for a key (a message box, the line editor) when
    no key has come yet. Loading and drawing take no
    time at all, like an infinitely fast PC. Runs are repeatable, fast (a
    few hundred cycles a second), and easy for the remake to match.
  * Video memory is plain RAM. The interpreter keeps its own 160x168
    picture buffer, which is what the remake is compared against.

Every service call the program makes that this file doesn't know is
printed, so it is easy to see what is missing. Addresses inside the
interpreter, and what they mean, are in docs/interpreter.md.

Python 3.8+, needs unicorn (pip install unicorn).
"""
import argparse, json, os, struct, sys, tempfile, time, zlib

from unicorn import Uc, UC_ARCH_X86, UC_MODE_16, UC_HOOK_INTR, UC_HOOK_INSN, UcError
from unicorn.x86_const import *

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_GAME = os.path.join(HERE, '..', 'Game_Files', 'Game')

PSP_SEG = 0x0800          # where the loader is put (any low segment works)
TOP_SEG = 0xA000          # 640K
STUB_SEG = 0xF000         # default interrupt handlers live here
STUB_OFS = 0x0100         # F000:0100 + n*4 = "int F1 / db n / iret"
TRAP = 0xF1
BIOS_TICKS = 0x046C

# Addresses inside the v2.917 interpreter (AGI code segment offsets; the AGI
# file offset is 200h more) and its data segment (AGIDATA.OVL, DS offsets).
CODE_CYCLE_WAIT = 0x7EB1   # waits until the 1/20 s counter reaches v10 (once per cycle)
CODE_WAIT_LOOP = 0x7EB6    # the loop inside it
CODE_PUT_CHAR = 0x29F6     # prints one character at the BIOS cursor (char = first argument)
# Loops that wait for a key: each calls the event reader again until a key
# comes (AGI 4618h Enter/Esc after a message, 45D7h any key for the line
# editor, 1D5Eh a message box with a time limit, 4529h any event, used by
# the menu).
# 8E2Bh is the trace window's key wait (debug mode, Scroll Lock).
CODE_WAIT_POLLS = (0x4620, 0x45DC, 0x1D71, 0x453E, 0x8E2B)
# have.key (09BEh) reads one event at 09C5h. Logic 55 (the F1 help screens)
# loops on it inside one cycle, so from the second read in a cycle on, a
# read with no event waiting lets time pass like the loops above.
CODE_HAVE_KEY_READ = 0x09C5
DS_VARS = 0x0009           # v0..v255
DS_FLAGS = 0x0109          # f0..f255, 32 bytes, bit 7 of byte 0 = f0
DS_TICKS = 0x177A          # 1/20 s counter the cycle wait compares with v10
DS_PICBUF_SEG = 0x1365     # segment of the 160x168 picture buffer (colour low nibble, priority high)
DS_OBJ_FIRST = 0x0963      # pointer to the first animated object
DS_OBJ_END = 0x0965        # pointer just past the last one
DS_CLOCK = 0x0129          # dword: 1/20 s ticks since the start
DS_CLOCK_FRAC = 0x177C     # 1/20 s ticks towards the next second
OBJ_SIZE = 0x2B            # bytes per animated object

# Scan code -> (ascii) for the keys a script can press.
SCAN = {}
for row, first in (('1234567890-=', 2), ('qwertyuiop[]', 16), ("asdfghjkl;'`", 30), ('zxcvbnm,./', 44)):
    for i, ch in enumerate(row):
        SCAN[ch] = first + i
SHIFTED = dict(zip('!@#$%^&*()_+QWERTYUIOP{}ASDFGHJKL:"~ZXCVBNM<>?', '1234567890-=qwertyuiop[]asdfghjkl;\'`zxcvbnm,./'))
NAMED = {'enter': (0x1C, 13), 'esc': (0x01, 27), 'space': (0x39, 32), 'bs': (0x0E, 8), 'tab': (0x0F, 9),
         'up': (0x48, 0), 'down': (0x50, 0), 'left': (0x4B, 0), 'right': (0x4D, 0),
         'home': (0x47, 0), 'end': (0x4F, 0), 'pgup': (0x49, 0), 'pgdn': (0x51, 0), 'center': (0x4C, 0)}
NAMED['scroll'] = (0x46, 0)       # Scroll Lock: a toggle in the shift state, not a key
for i in range(10):
    NAMED['f%d' % (i + 1)] = (0x3B + i, 0)
for ch in 'abcdefghijklmnopqrstuvwxyz':
    NAMED['alt-' + ch] = (SCAN[ch], 0)
    NAMED['ctrl-' + ch] = (SCAN[ch], ord(ch) - 96)


class Halt(Exception):
    pass


class DosFile:
    def __init__(self, path, data, writable):
        self.path, self.data, self.pos, self.writable = path, bytearray(data), 0, writable


class AgiSim:
    def __init__(self, game, args='', save_dir=None, timer_insns=10000, video='ega', verbose=False,
                 cwd='SIERRA'):
        self.game = os.path.abspath(game)
        self.save_dir = save_dir or tempfile.mkdtemp(prefix='agisim_')
        self.cwd = cwd             # the current directory on C: ('' = C:\)
        self.timer_insns = timer_insns
        self.verbose = verbose
        self.uc = uc = Uc(UC_ARCH_X86, UC_MODE_16)
        uc.mem_map(0, 0x110000)
        self.files = {}
        self.next_handle = 5
        self.keys = []             # BIOS keyboard buffer: (scan << 8 | ascii) words
        self.shift = 0             # BIOS shift state: only Scroll Lock (10h) is used
        self.pending_scans = []    # (scan code, ascii) still to go through port 60h / int 9
        self.stop_at_cycle = 1 << 62
        self.idle_limit = 600      # ticks outside the cycle loop before run() gives up
        self.waiting = False       # run() returned because the game is waiting for a key
        self._resume_at = None
        self.ticks = 0
        self.sound_log = []        # (tick, port, value) for the sound ports C0h, 42h, 43h, 61h
        self.unknown = set()
        self.exited = None
        self.mem_blocks = {}       # seg -> paragraphs
        self.dta = (PSP_SEG, 0x80)
        self.ports = {}
        self.video = video
        self._last_scan, self._last_ascii = 0, None
        self.cursor = (0, 0)
        self.text = [[' '] * 40 for _ in range(25)]
        self.code_seg = None       # set when the interpreter's cycle wait first runs
        self.data_seg = None
        self.cycles = 0
        self.at_cycle = None       # called with self at the start of every cycle
        self._stop_reason = None
        self.events = []           # keys and BIOS time reads since the last state() (for lockstep)
        self._poll_resume = None   # wait loop we just gave a tick at
        self._have_key_reads = 0   # have.key event reads this cycle
        self._need_tick = False    # this cycle hasn't had its timer tick yet
        self._busy_irq = False
        self._last_busy = 0

        # Interrupt vectors -> stubs that trap back into Python.
        for n in range(256):
            ofs = STUB_OFS + n * 4
            uc.mem_write(STUB_SEG * 16 + ofs, bytes([0xCD, TRAP, n, 0xCF]))
            uc.mem_write(n * 4, struct.pack('<HH', ofs, STUB_SEG))
        # BIOS data area and machine id (FC = PC/AT, so not a PCjr).
        uc.mem_write(0x410, struct.pack('<H', 0x0021 if video != 'hercules' else 0x0031))
        uc.mem_write(0x413, struct.pack('<H', 640))
        uc.mem_write(0x449, bytes([3]))
        uc.mem_write(0x44A, struct.pack('<H', 80))
        uc.mem_write(0x463, struct.pack('<H', 0x3D4 if video != 'hercules' else 0x3B4))
        uc.mem_write(0x487, bytes([0x60]))     # EGA present, 256K
        uc.mem_write(0x488, bytes([0x09]))     # EGA switches: enhanced colour display
        uc.mem_write(0xFFFFE, bytes([0xFC]))

        # Load LL.COM as a COM program.
        com = self._read_game('LL.COM')
        base = PSP_SEG * 16
        psp = bytearray(256)
        psp[0:2] = b'\xCD\x20'
        psp[2:4] = struct.pack('<H', TOP_SEG)
        tail = (' ' + args) if args else ''
        psp[0x80] = len(tail)
        psp[0x81:0x81 + len(tail) + 1] = tail.encode() + b'\r'
        uc.mem_write(base, bytes(psp))
        uc.mem_write(base + 0x100, com)
        self.mem_blocks[PSP_SEG] = TOP_SEG - PSP_SEG
        for r in (UC_X86_REG_CS, UC_X86_REG_DS, UC_X86_REG_ES, UC_X86_REG_SS):
            uc.reg_write(r, PSP_SEG)
        uc.reg_write(UC_X86_REG_SP, 0xFFFE)
        uc.mem_write(base + 0xFFFE, b'\0\0')
        self.ip = 0x100
        uc.hook_add(UC_HOOK_INTR, self._intr)
        self._cycle_hooks = None
        uc.hook_add(UC_HOOK_INSN, self._in, None, 1, 0, UC_X86_INS_IN)
        uc.hook_add(UC_HOOK_INSN, self._out, None, 1, 0, UC_X86_INS_OUT)

    # ---- helpers -------------------------------------------------------
    def reg(self, r):
        return self.uc.reg_read(r)

    def set(self, r, v):
        self.uc.reg_write(r, v & 0xFFFF)

    def mem(self, addr, n):
        return bytes(self.uc.mem_read(addr, n))

    def lin(self, seg, ofs):
        return (seg * 16 + ofs) & 0xFFFFF

    def asciiz(self, seg, ofs):
        a = self.lin(seg, ofs)
        s = bytearray()
        while len(s) < 128:
            b = self.uc.mem_read(a + len(s), 1)[0]
            if b == 0:
                break
            s.append(b)
        return s.decode('latin-1')

    def _read_game(self, name):
        for f in os.listdir(self.game):
            if f.lower() == name.lower():
                return open(os.path.join(self.game, f), 'rb').read()
        raise FileNotFoundError(name)

    def _find_path(self, name):
        """DOS name -> host path. Reads come from the game folder (or the save
        folder if the file was written there); writes go to the save folder."""
        name = name.replace('\\', '/').split('/')[-1].split(':')[-1]
        for d in (self.save_dir, self.game):
            for f in os.listdir(d):
                if f.lower() == name.lower():
                    return os.path.join(d, f)
        return None

    def _stack_flags(self, cf=None, zf=None):
        """Change the flags the trap's IRET will pop (SS:SP+4)."""
        a = self.lin(self.reg(UC_X86_REG_SS), self.reg(UC_X86_REG_SP) + 4)
        fl = struct.unpack('<H', self.mem(a, 2))[0]
        if cf is not None:
            fl = (fl | 1) if cf else (fl & ~1)
        if zf is not None:
            fl = (fl | 0x40) if zf else (fl & ~0x40)
        self.uc.mem_write(a, struct.pack('<H', fl & 0xFFFF))

    def _push(self, v):
        sp = (self.reg(UC_X86_REG_SP) - 2) & 0xFFFF
        self.set(UC_X86_REG_SP, sp)
        self.uc.mem_write(self.lin(self.reg(UC_X86_REG_SS), sp), struct.pack('<H', v & 0xFFFF))

    def raise_int(self, n, ret_ip=None):
        """Do what the CPU does for an interrupt: push flags, CS, IP; jump via the IVT."""
        fl = self.reg(UC_X86_REG_EFLAGS)
        self._push(fl)
        self._push(self.reg(UC_X86_REG_CS))
        self._push(self.reg(UC_X86_REG_IP) if ret_ip is None else ret_ip)
        self.set(UC_X86_REG_EFLAGS, fl & ~0x300)       # clear IF and TF
        ofs, seg = struct.unpack('<HH', self.mem(n * 4, 4))
        self.set(UC_X86_REG_CS, seg)
        self.set(UC_X86_REG_IP, ofs)

    # ---- interrupts ----------------------------------------------------
    def _intr(self, uc, intno, _):
        if intno != TRAP:
            # A software "int n": Unicorn has already stepped IP past it.
            self.raise_int(intno)
            return
        ip = self.reg(UC_X86_REG_IP)
        n = self.mem(self.lin(self.reg(UC_X86_REG_CS), ip), 1)[0]
        self.set(UC_X86_REG_IP, ip + 1)           # skip the vector byte; IRET follows
        h = getattr(self, 'int_%02x' % n, None)
        if h:
            h()
        else:
            self._unknown('int %02Xh ax=%04X' % (n, self.reg(UC_X86_REG_AX)))

    def _found_interpreter(self, cs):
        """The interpreter just installed its timer handler (AGI 845Ah): we know
        its code segment now, so hook the cycle wait."""
        self.code_seg = cs
        from unicorn import UC_HOOK_CODE
        a = cs * 16
        self.uc.hook_add(UC_HOOK_CODE, self._cycle_start, None, a + CODE_CYCLE_WAIT, a + CODE_CYCLE_WAIT)
        self.uc.hook_add(UC_HOOK_CODE, self._wait_loop, None, a + CODE_WAIT_LOOP, a + CODE_WAIT_LOOP)
        self.uc.hook_add(UC_HOOK_CODE, self._put_char, None, a + CODE_PUT_CHAR, a + CODE_PUT_CHAR)
        for site in CODE_WAIT_POLLS:
            self.uc.hook_add(UC_HOOK_CODE, self._wait_poll, None, a + site, a + site)
        self.uc.hook_add(UC_HOOK_CODE, self._have_key_read, None, a + CODE_HAVE_KEY_READ,
                         a + CODE_HAVE_KEY_READ)

    def _have_key_read(self, uc, addr, size, _):
        if self._poll_resume == addr:
            self._poll_resume = None
            return
        self._have_key_reads += 1
        if self._have_key_reads >= 2:
            self._wait_poll(uc, addr, size, _)

    def _wait_poll(self, uc, addr, size, _):
        # A loop waiting for a key is about to look again, and no event is
        # there: time passes (a tick, or the next key).
        if self._poll_resume == addr:
            self._poll_resume = None
            return
        ds = self.reg(UC_X86_REG_DS) * 16
        if self.mem(ds + 0x1202, 2) != self.mem(ds + 0x1204, 2):
            return
        self._poll_resume = addr
        self._stop_reason = 'poll'
        uc.emu_stop()

    def _cycle_start(self, uc, addr, size, _):
        if self._resume_at == addr:          # restarting where we stopped
            self._resume_at = None
            return
        if self.data_seg is None:
            self.data_seg = self.reg(UC_X86_REG_DS)
        self.cycles += 1
        self._have_key_reads = 0
        self._need_tick = True
        if self.at_cycle:
            self.at_cycle(self)
        if self.cycles >= self.stop_at_cycle:
            self._stop_reason = 'cycle'
            self._resume_at = addr
            uc.emu_stop()

    def _wait_loop(self, uc, addr, size, _):
        # Not enough 1/20 s ticks yet for this cycle: give the timer a tick.
        # Every cycle gets at least one 60 Hz tick, even at speed 0, or keys
        # (which the timer takes from the BIOS) would never come in.
        if self._need_tick or struct.unpack('<H', self.mem(self.data_seg * 16 + DS_TICKS, 2))[0] < self.var(10):
            self._need_tick = False
            self._stop_reason = 'tick'
            uc.emu_stop()

    def _put_char(self, uc, addr, size, _):
        sp = self.reg(UC_X86_REG_SP)
        ch = self.mem(self.lin(self.reg(UC_X86_REG_SS), sp + 2), 1)[0]
        r, c = self.cursor
        if 32 <= ch < 127 and 0 <= r < 25 and 0 <= c < 40:
            self.text[r][c] = chr(ch)

    # ---- interpreter state ---------------------------------------------
    def var(self, n):
        return self.mem(self.data_seg * 16 + DS_VARS + n, 1)[0]

    def vars(self):
        return self.mem(self.data_seg * 16 + DS_VARS, 256)

    def flag(self, n):
        return (self.mem(self.data_seg * 16 + DS_FLAGS + n // 8, 1)[0] >> (7 - n % 8)) & 1

    def flags(self):
        return self.mem(self.data_seg * 16 + DS_FLAGS, 32)

    def screen_text(self):
        """The text the game has written (status line, messages, input line)."""
        return '\n'.join(''.join(r).rstrip() for r in self.text)

    def picture_buffer(self):
        """The interpreter's 160x168 screen buffer: colour in the low nibble,
        priority in the high nibble (sprites included)."""
        seg = struct.unpack('<H', self.mem(self.data_seg * 16 + DS_PICBUF_SEG, 2))[0]
        return self.mem(seg * 16, 160 * 168)

    def objects(self):
        """Raw bytes of every animated object (OBJ_SIZE each)."""
        a, b = struct.unpack('<HH', self.mem(self.data_seg * 16 + DS_OBJ_FIRST, 4))
        return self.mem(self.data_seg * 16 + a, max(0, b - a))

    def poke_var(self, n, value):
        self.uc.mem_write(self.data_seg * 16 + DS_VARS + n, bytes([value & 0xFF]))

    def poke_flag(self, n, on):
        a = self.data_seg * 16 + DS_FLAGS + n // 8
        b = self.mem(a, 1)[0]
        bit = 0x80 >> (n % 8)
        self.uc.mem_write(a, bytes([(b | bit) if on else (b & ~bit)]))

    def state(self):
        """One cycle's state as a dict (hex strings for the byte blocks)."""
        ds = self.data_seg * 16
        clock = struct.unpack('<IH', self.mem(ds + DS_CLOCK, 4) + self.mem(ds + DS_CLOCK_FRAC, 2))
        ev, self.events = self.events, []
        return {'cycle': self.cycles, 'ticks': self.ticks, 'room': self.var(0),
                'clock': list(clock), 'events': ev, 'pic_crc': zlib.crc32(self.picture_buffer()),
                'vars': self.vars().hex(), 'flags': self.flags().hex(), 'objects': self.objects().hex()}

    def play(self, script, log=None):
        """Run a key script. Plain characters are typed; {name} presses a named
        key (enter, esc, f1-f10, up, down, left, right, space, bs, tab,
        scroll for Scroll Lock...);
        {wait N} runs N cycles, stopping early if the game waits for a key;
        {cycles N} runs exactly N cycles."""
        i = 0
        while i < len(script):
            ch = script[i]
            if ch == '{':
                j = script.index('}', i)
                cmd = script[i + 1:j].split()
                i = j + 1
                if cmd[0] in ('wait', 'cycles'):
                    for _ in range(int(cmd[1])):
                        self.run(cycles=1)
                        if cmd[0] == 'wait' and self.waiting:
                            break
                else:
                    self.press(cmd[0])
            else:
                self.press(ch)
                i += 1
        # let typed keys go through
        while self.pending_scans:
            self.run(cycles=1)
            if self.waiting:
                self.run(insns=self.timer_insns * 4)

    # ---- keyboard ------------------------------------------------------
    def press(self, key):
        """Press and release one key: a character, or a name like 'enter', 'f3'."""
        if key in NAMED:
            scan, asc = NAMED[key]
        elif key in SHIFTED:
            scan, asc = SCAN[SHIFTED[key]], ord(key)
        elif key.lower() in SCAN:
            scan, asc = SCAN[key.lower()], ord(key)
        elif key == ' ':
            scan, asc = NAMED['space']
        else:
            raise ValueError('unknown key %r' % key)
        self.pending_scans += [(scan, asc), (scan | 0x80, None)]

    def _unknown(self, what):
        if what not in self.unknown:
            self.unknown.add(what)
            print('agisim: not handled:', what, file=sys.stderr)

    def int_26(self):
        pass

    def int_08(self):                 # BIOS timer: count ticks, then int 1Ch
        t = struct.unpack('<I', self.mem(BIOS_TICKS, 4))[0] + 1
        self.uc.mem_write(BIOS_TICKS, struct.pack('<I', t))
        self.raise_int(0x1C)

    def int_1c(self):
        pass

    def int_09(self):
        # BIOS keyboard handler: put the key in the buffer the int 16h code reads.
        if self._last_ascii is not None and self._last_scan == 0x46:
            # Scroll Lock: the BIOS flips bit 10h of the shift state (int
            # 16h ah=2). Recorded as key -1 for the replay.
            self.shift ^= 0x10
            self.events.append(['key', -1, self._last_busy, self.ticks])
            self._last_ascii = None
        elif self._last_ascii is not None:
            k = (self._last_scan << 8) | self._last_ascii
            self.keys.append(k)
            self.events.append(['key', k, self._last_busy, self.ticks])
            self._last_ascii = None

    def int_11(self):
        self.set(UC_X86_REG_AX, struct.unpack('<H', self.mem(0x410, 2))[0])

    def int_12(self):
        self.set(UC_X86_REG_AX, 640)

    def int_10(self):
        ah = self.reg(UC_X86_REG_AH)
        if ah == 0x00:
            self.uc.mem_write(0x449, bytes([self.reg(UC_X86_REG_AL) & 0x7F]))
        elif ah == 0x0F:
            self.set(UC_X86_REG_AX, (80 << 8) | self.mem(0x449, 1)[0])
            self.set(UC_X86_REG_BX, self.reg(UC_X86_REG_BX) & 0x00FF)
        elif ah == 0x12:             # EGA info: colour, 256K
            if self.reg(UC_X86_REG_BL) == 0x10 and self.video == 'ega':
                self.set(UC_X86_REG_BX, 0x0003)
                self.set(UC_X86_REG_CX, 0x0009)
        elif ah == 0x1A:             # VGA display combination: not supported
            pass
        elif ah == 0x02:
            self.cursor = (self.reg(UC_X86_REG_DH), self.reg(UC_X86_REG_DL))
        elif ah in (0x06, 0x07):
            # Clear (AL=0) or scroll a window: keep the text copy in step.
            r0, c0, r1, c1 = (self.reg(UC_X86_REG_CH), self.reg(UC_X86_REG_CL),
                              self.reg(UC_X86_REG_DH), self.reg(UC_X86_REG_DL))
            n = self.reg(UC_X86_REG_AL)
            rows = list(range(r0, min(r1, 24) + 1))
            if ah == 0x07:
                rows.reverse()
            for r in rows:
                src = r + n if ah == 0x06 else r - n
                for c in range(c0, min(c1, 39) + 1):
                    self.text[r][c] = self.text[src][c] if n and r0 <= src <= r1 else ' '
        elif ah == 0x03:
            self.set(UC_X86_REG_DX, (self.cursor[0] << 8) | self.cursor[1]); self.set(UC_X86_REG_CX, 0x0607)
        elif ah in (0x01, 0x05, 0x09, 0x0A, 0x0B, 0x0C, 0x0E, 0x10, 0x11):
            pass                     # drawing goes to RAM we don't look at
        elif ah == 0x08:
            self.set(UC_X86_REG_AX, 0x0720)
        else:
            self._unknown('int 10h ah=%02X' % ah)

    def int_16(self):
        ah = self.reg(UC_X86_REG_AH)
        if ah in (0x00, 0x10):
            if not self.keys:
                raise Halt('waiting for a key')
            self.set(UC_X86_REG_AX, self.keys.pop(0))
        elif ah in (0x01, 0x11):
            if self.keys:
                self.set(UC_X86_REG_AX, self.keys[0]); self._stack_flags(zf=False)
            else:
                self._stack_flags(zf=True)
        elif ah in (0x02, 0x12):
            self.set(UC_X86_REG_AX, (self.reg(UC_X86_REG_AX) & 0xFF00) | self.shift)
        else:
            self._unknown('int 16h ah=%02X' % ah)

    def int_1a(self):
        ah = self.reg(UC_X86_REG_AH)
        if ah == 0x00:
            t = struct.unpack('<I', self.mem(BIOS_TICKS, 4))[0]
            self.set(UC_X86_REG_CX, t >> 16); self.set(UC_X86_REG_DX, t); self.set(UC_X86_REG_AX, 0)
            self.events.append(['time', t & 0xFFFF])
        else:
            self._unknown('int 1Ah ah=%02X' % ah)

    def int_15(self):                # AT services: none (e.g. C0h system config)
        self.set(UC_X86_REG_AX, (0x86 << 8) | self.reg(UC_X86_REG_AL))
        self._stack_flags(cf=True)

    def int_20(self):
        raise Halt('exit')

    def int_23(self):
        pass

    def int_24(self):
        self.set(UC_X86_REG_AX, 3)

    def int_21(self):
        ah = self.reg(UC_X86_REG_AH)
        al = self.reg(UC_X86_REG_AL)
        ds, dx = self.reg(UC_X86_REG_DS), self.reg(UC_X86_REG_DX)
        ok = True
        if ah == 0x30:
            self.set(UC_X86_REG_AX, 0x1E03); self.set(UC_X86_REG_BX, 0); self.set(UC_X86_REG_CX, 0)
        elif ah == 0x25:
            self.uc.mem_write(al * 4, struct.pack('<HH', dx, ds))
            if al == 8 and self.code_seg is None and dx == 0x845A:
                self._found_interpreter(ds)
        elif ah == 0x35:
            ofs, seg = struct.unpack('<HH', self.mem(al * 4, 4))
            self.set(UC_X86_REG_BX, ofs); self.set(UC_X86_REG_ES, seg)
        elif ah == 0x4A:
            seg, want = self.reg(UC_X86_REG_ES), self.reg(UC_X86_REG_BX)
            limit = min([s for s in self.mem_blocks if s > seg] + [TOP_SEG])
            if seg + want <= limit:
                self.mem_blocks[seg] = want
            else:
                self.set(UC_X86_REG_BX, limit - seg); self.set(UC_X86_REG_AX, 8); ok = False
        elif ah == 0x48:
            want = self.reg(UC_X86_REG_BX)
            seg, size = self._largest_free()
            if want <= size:
                self.mem_blocks[seg] = want
                self.set(UC_X86_REG_AX, seg)
            else:
                self.set(UC_X86_REG_BX, size); self.set(UC_X86_REG_AX, 8); ok = False
        elif ah == 0x49:
            self.mem_blocks.pop(self.reg(UC_X86_REG_ES), None)
        elif ah == 0x3D or ah == 0x3C:
            name = self.asciiz(ds, dx)
            path = self._find_path(name)
            if ah == 0x3C:
                path = os.path.join(self.save_dir, name.replace('\\', '/').split('/')[-1].split(':')[-1])
                data, w = b'', True
            elif path is None:
                self.set(UC_X86_REG_AX, 2); ok = False
                if self.verbose:
                    print('agisim: open %s: not found' % name, file=sys.stderr)
            else:
                data, w = open(path, 'rb').read(), (al & 3) != 0
                if w and not path.startswith(self.save_dir):
                    path = os.path.join(self.save_dir, os.path.basename(path))
            if ok:
                h = self.next_handle; self.next_handle += 1
                self.files[h] = DosFile(path, data, w)
                self.set(UC_X86_REG_AX, h)
                if self.verbose:
                    print('agisim: open %s -> %d' % (name, h), file=sys.stderr)
        elif ah == 0x3E:
            f = self.files.pop(self.reg(UC_X86_REG_BX), None)
            if f and f.writable:
                open(f.path, 'wb').write(f.data)
        elif ah == 0x3F:
            f = self.files.get(self.reg(UC_X86_REG_BX))
            if f is None:
                n = 0          # stdin etc.: nothing
            else:
                n = min(self.reg(UC_X86_REG_CX), len(f.data) - f.pos)
                self.uc.mem_write(self.lin(ds, dx), bytes(f.data[f.pos:f.pos + n])); f.pos += n
            self.set(UC_X86_REG_AX, n)
        elif ah == 0x40:
            bx, cx = self.reg(UC_X86_REG_BX), self.reg(UC_X86_REG_CX)
            data = self.mem(self.lin(ds, dx), cx)
            f = self.files.get(bx)
            if f is not None:
                f.data[f.pos:f.pos + cx] = data; f.pos += cx
            elif self.verbose:
                print('agisim: write %d: %r' % (bx, data), file=sys.stderr)
            self.set(UC_X86_REG_AX, cx)
        elif ah == 0x42:
            f = self.files.get(self.reg(UC_X86_REG_BX))
            o = (self.reg(UC_X86_REG_CX) << 16) | dx
            if o & 0x80000000:
                o -= 1 << 32
            base = [0, f.pos, len(f.data)][al]
            f.pos = max(0, base + o)
            self.set(UC_X86_REG_AX, f.pos & 0xFFFF); self.set(UC_X86_REG_DX, f.pos >> 16)
        elif ah == 0x44:
            if al == 0x00:
                bx = self.reg(UC_X86_REG_BX)
                self.set(UC_X86_REG_DX, 0x80D3 if bx < 5 else 0x0002)
            else:
                self.set(UC_X86_REG_AX, 1); ok = False
        elif ah == 0x2A:     # Friday 11 Dec 1987 (fixed so runs repeat)
            self.set(UC_X86_REG_CX, 1987); self.set(UC_X86_REG_DX, 0x0C0B); self.set(UC_X86_REG_AX, 0x2A05)
        elif ah == 0x2C:
            t = struct.unpack('<I', self.mem(BIOS_TICKS, 4))[0]
            secs = t * 10 // 182
            self.set(UC_X86_REG_CX, ((12 + secs // 3600) % 24) << 8 | (secs // 60) % 60)
            self.set(UC_X86_REG_DX, (secs % 60) << 8 | (t * 55 // 10) % 100)
        elif ah == 0x19:
            self.set(UC_X86_REG_AX, (ah << 8) | 2)      # C:
        elif ah == 0x0E:
            self.set(UC_X86_REG_AX, (ah << 8) | 26)
        elif ah == 0x47:
            self.uc.mem_write(self.lin(ds, self.reg(UC_X86_REG_SI)), self.cwd.encode() + b'\0')
        elif ah == 0x3B:
            pass
        elif ah == 0x4E:
            # Find first: the save screens use it (attribute 10h) to check a
            # directory exists. The disk is pretend: C:\ and the current
            # folder (SIERRA unless --cwd says otherwise, see 47h) exist, and
            # any folder made inside the save folder.
            name = self.asciiz(ds, dx).replace('\\', '/').split(':')[-1].strip('/').lower()
            parts = [x for x in name.split('/') if x]
            if parts and self.cwd and parts[0] == self.cwd.lower():
                parts = parts[1:]
            if not os.path.isdir(os.path.join(self.save_dir, *parts)):
                self.set(UC_X86_REG_AX, 18); ok = False
        elif ah == 0x57:
            # File date and time (CX time, DX date, DOS format) from the host file.
            f = self.files.get(self.reg(UC_X86_REG_BX))
            t = time.localtime(os.path.getmtime(f.path) if f and os.path.exists(f.path) else 0)
            self.set(UC_X86_REG_CX, (t.tm_hour << 11) | (t.tm_min << 5) | (t.tm_sec // 2))
            self.set(UC_X86_REG_DX, ((max(t.tm_year, 1980) - 1980) << 9) | (t.tm_mon << 5) | t.tm_mday)
        elif ah == 0x1A:
            self.dta = (ds, dx)
        elif ah == 0x2F:
            self.set(UC_X86_REG_ES, self.dta[0]); self.set(UC_X86_REG_BX, self.dta[1])
        elif ah == 0x33:
            self.set(UC_X86_REG_DX, 0)
        elif ah == 0x36:
            self.set(UC_X86_REG_AX, 4); self.set(UC_X86_REG_BX, 4000)
            self.set(UC_X86_REG_CX, 512); self.set(UC_X86_REG_DX, 8000)
        elif ah == 0x41:
            p = self._find_path(self.asciiz(ds, dx))
            if p and p.startswith(self.save_dir):
                os.remove(p)
            else:
                self.set(UC_X86_REG_AX, 2); ok = False
        elif ah == 0x09:
            a = self.lin(ds, dx); s = bytearray()
            while self.mem(a + len(s), 1) != b'$' and len(s) < 1000:
                s += self.mem(a + len(s), 1)
            print('agisim: DOS says:', s.decode('latin-1'), file=sys.stderr)
        elif ah in (0x02, 0x06):
            pass
        elif ah == 0x0D:
            pass
        elif ah == 0x4C:
            self.exited = al
            raise Halt('exit %d' % al)
        elif ah == 0x26:              # create a new PSP at DX (copy of ours)
            self.uc.mem_write(self.lin(dx, 0), self.mem(self.lin(PSP_SEG, 0), 256))
        elif ah == 0x62:
            self.set(UC_X86_REG_BX, PSP_SEG)
        else:
            self._unknown('int 21h ah=%02X' % ah)
        self._stack_flags(cf=not ok)

    def _largest_free(self):
        used = sorted((s, s + n) for s, n in self.mem_blocks.items())
        best, start = (0, 0), PSP_SEG
        for s, e in used:
            if s - start > best[1]:
                best = (start, s - start)
            start = max(start, e + 1)       # +1 paragraph, like a DOS MCB
        if TOP_SEG - start > best[1]:
            best = (start, TOP_SEG - start)
        return best

    # ---- ports ---------------------------------------------------------
    def _in(self, uc, port, size, _):
        if port == 0x3DA or port == 0x3BA:      # status: flip retrace bits
            # (bit 7 is the Hercules vertical sync, which HGC_GRAF waits on)
            self.ports[port] = self.ports.get(port, 0) ^ (0x89 if port == 0x3BA else 0x09)
            return self.ports[port]
        if port == 0x60:
            return self.ports.get(0x60, 0)
        if port == 0x61:
            return self.ports.get(0x61, 0)
        if port == 0x201:                         # no joystick
            return 0xFF
        return self.ports.get(port, 0)

    def _out(self, uc, port, size, value, _):
        if port in (0xC0, 0x42, 0x43, 0x61):
            self.sound_log.append((self.ticks, port, value & 0xFF))
        self.ports[port] = value

    # ---- running -------------------------------------------------------
    def run(self, insns=None, cycles=None):
        """Run until `cycles` more interpreter cycles have started (or about
        `insns` instructions). Timer ticks are given only while the interpreter
        waits: for the next cycle (so one cycle always gets exactly v10 ticks
        of 1/20 s), or for a key (a loop waiting for a key finds the event
        queue empty). Keys queued with press() go in one per cycle, through port 60h
        and int 9 like real ones; while it waits for a key, the next key comes
        instead of a tick."""
        uc = self.uc
        if cycles is not None:
            self.stop_at_cycle = self.cycles + cycles
        self.waiting = False
        left = insns if insns is not None else 1 << 62
        idle = 0
        while left > 0:
            n = min(left, self.timer_insns)
            cs = self.reg(UC_X86_REG_CS)
            ip = self.ip if self.ip is not None else self.reg(UC_X86_REG_IP)
            self.ip = None
            self._stop_reason = None
            before = self.cycles
            try:
                uc.emu_start(self.lin(cs, ip), 0x200000, count=n)
            except UcError as e:
                raise Halt('CPU error %s at %04X:%04X' % (e, self.reg(UC_X86_REG_CS), self.reg(UC_X86_REG_IP)))
            left -= n   # (an upper bound; emu_stop may end the slice early)
            if self._stop_reason == 'cycle':
                if self.pending_scans:
                    self._key_irq()
                return
            if self._stop_reason in ('tick', 'poll') or self.code_seg is None:
                # Waiting for the timer, or for a key (or still loading).
                if self._stop_reason == 'poll':
                    idle += 1
                    if idle > self.idle_limit and not self.pending_scans:
                        self.waiting = True
                        return
                if self.reg(UC_X86_REG_EFLAGS) & 0x200 or self._stop_reason == 'poll':
                    if self._stop_reason == 'poll' and self.pending_scans:
                        self._busy_irq = True
                        self._key_irq()
                        self._busy_irq = False
                    else:
                        self.ticks += 1
                        self.raise_int(8)

    def _key_irq(self):
        scan, asc = self.pending_scans.pop(0)
        self.ports[0x60] = scan
        self._last_scan, self._last_ascii = scan, asc
        self._last_busy = 1 if self._busy_irq else 0   # given while it waited for a key?
        self.raise_int(9)


def selftest(game):
    """Known facts about the real game, checked in the emulator."""
    sys.path.insert(0, HERE)
    import extract_graphics as eg
    from agi_resources import read_resource
    fails = 0

    def check(what, ok):
        nonlocal fails
        print('%s  %s' % ('ok  ' if ok else 'FAIL', what))
        fails += not ok

    sim = AgiSim(game, args='-e')
    sim.run(cycles=2)
    check('the title room (1) starts on cycle 2', sim.var(0) == 1)
    pic = eg.Picture(read_resource(game, 'picture', 1), eg.DriverTables(game))
    buf = sim.picture_buffer()
    check('priority screen = picture 1 drawn by extract_graphics.py',
          all((buf[i] >> 4) == pic.pri[i] for i in range(160 * 168)))
    diff = [i for i in range(160 * 168) if (buf[i] & 15) != pic.vis[i]]
    check('visual screen = picture 1 except the title lettering (x 4-77, y 5-87)',
          all(4 <= i % 160 <= 77 and 5 <= i // 160 <= 87 for i in diff))
    check('v90 money = 94 and v7 max score = 222 after set-up', sim.var(90) == 94 and sim.var(7) == 222)
    sec = sim.var(11)
    sim.run(cycles=100)
    check('clock: v10 = 2, so 100 cycles add exactly 10 seconds to v11', sim.var(10) == 2 and sim.var(11) == sec + 10)
    sim.play('{enter}{wait 10}')
    check('Enter leaves the title for the age check (room 6)', sim.var(0) == 6)
    check('the warning message is on screen', 'contains some elements of' in sim.screen_text())
    sim.play('{enter}{wait 10}')
    check('then it asks your age', 'How old are you?' in sim.screen_text())
    print('%d failed' % fails)
    return 1 if fails else 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--game', default=DEFAULT_GAME, help='game folder (default ../Game_Files/Game)')
    ap.add_argument('--args', default='-e', help='interpreter switches: -e EGA (default), -r CGA RGB, -h Hercules...')
    ap.add_argument('--keys', default='', help='key script, e.g. "{wait 100}{enter}{wait 50}30{enter}"')
    ap.add_argument('--cycles', type=int, default=100, help='cycles to run after the key script (default 100)')
    ap.add_argument('--dump', help='folder for state.jsonl (every cycle), picture.bin, screen.txt, sound.txt')
    ap.add_argument('--save-dir', help='folder for saved games (default: a new temporary one)')
    ap.add_argument('--cwd', default='SIERRA',
                    help='current directory on drive C: (default SIERRA; --cwd= for C:\\, as the remakes use)')
    ap.add_argument('-v', '--verbose', action='store_true', help='log file opens and DOS output')
    ap.add_argument('--selftest', action='store_true', help='check the emulator against known facts and stop')
    a = ap.parse_args()
    if a.selftest:
        sys.exit(selftest(a.game))
    sim = AgiSim(a.game, args=a.args, save_dir=a.save_dir, verbose=a.verbose, cwd=a.cwd)
    log = None
    if a.dump:
        os.makedirs(a.dump, exist_ok=True)
        log = open(os.path.join(a.dump, 'state.jsonl'), 'w')
        sim.at_cycle = lambda s: log.write(json.dumps(s.state()) + '\n')
    try:
        sim.play(a.keys)
        for _ in range(a.cycles):
            sim.run(cycles=1)
            if sim.waiting:
                break
        why = 'waiting for a key' if sim.waiting else 'done'
    except Halt as h:
        why = str(h)
    if log and sim.data_seg:
        # The end, in the middle of a cycle: its keys and timer ticks, for
        # test/lockstep.py in the remake (not a whole cycle, so not compared).
        log.write(json.dumps(dict(sim.state(), final=True, waiting=bool(sim.waiting))) + '\n')
    print('Stopped (%s) at cycle %d, room %d, %d timer ticks.' % (why, sim.cycles, sim.var(0) if sim.data_seg else -1, sim.ticks))
    print(sim.screen_text().rstrip('\n'))
    if a.dump and sim.data_seg:
        log.close()
        open(os.path.join(a.dump, 'picture.bin'), 'wb').write(sim.picture_buffer())
        with open(os.path.join(a.dump, 'sound.txt'), 'w') as f:
            for t, port, v in sim.sound_log:
                f.write('%d %02X %02X\n' % (t, port, v))
        open(os.path.join(a.dump, 'screen.txt'), 'w').write(sim.screen_text() + '\n')
        # Video memory as the program left it: with -h the Hercules page the
        # driver draws on (segment in DS:1367, 32 KB), else the CGA/EGA
        # text-or-mode-4 area (B800:0000, 16 KB). Our BIOS doesn't draw text
        # in graphics modes, but the Hercules driver draws its own (int 10h
        # hook), so -h is complete.
        if '-h' in a.args.split():
            seg = struct.unpack('<H', sim.mem(sim.data_seg * 16 + 0x1367, 2))[0]
            vram = sim.mem(seg * 16, 0x8000)
            # and the driver's dot-pattern buffer (seg [DS:1369])
            hseg = struct.unpack('<H', sim.mem(sim.data_seg * 16 + 0x1369, 2))[0]
            open(os.path.join(a.dump, 'hercbuf.bin'), 'wb').write(bytes(sim.mem(hseg * 16, 0x6900)))
        else:
            vram = sim.mem(0xB8000, 0x4000)
        open(os.path.join(a.dump, 'vram.bin'), 'wb').write(bytes(vram))
        print('Wrote', a.dump)


if __name__ == '__main__':
    main()
