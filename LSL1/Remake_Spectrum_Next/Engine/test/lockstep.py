#!/usr/bin/env python3
"""
Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
Dec 2026 using Claude Opus 5.5
"Guided" by Brett Hallen
Original game by Al Lowe (Sierra On-Line)

lockstep.py: runs the real 1987 interpreter (Original_IBM/tools/agisim.py,
under Unicorn) and the Next's interpreter (LSL1.NEX in run_nex.py's model of
the Next) on the same keys, and compares their state at the start of every
cycle: all 256 variables, all 256 flags, every animated object's record and
the picture buffer (a CRC).

TL;DR:
    python3 test/lockstep.py --keys "{wait 100}{enter}{wait 100}" --cycles 300

How: agisim records what came in from outside during each cycle (the 60 Hz
timer ticks, the keys and when, the BIOS clock reads). The model gives the
Next's program the same, by stopping at its host_* routines (host.asm) and
doing their work here, as Remake_SDL3/tools/lslrun.c does for the desktop
port. The clock (v11-v14) is time passing outside the game, so it comes
from the original. Left out of the comparison, as Remake_SDL3's
lockstep.py: v8 (free memory) and the object fields that are pointers.

Needs pip install unicorn z80 pillow, the game files (--game), LSL1.NEX
built and lslconv's files in build/sd/LSL1. Python 3.8+.
"""
import argparse
import json
import os
import shutil
import subprocess
import sys
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import run_nex                                          # noqa: E402

OBJ_SIZE = 0x2B
OBJ_FIELDS = [
    (0x00, 1, 'step_time'), (0x01, 1, 'step_count'), (0x02, 1, 'num'), (0x03, 2, 'x'),
    (0x05, 2, 'y'), (0x07, 1, 'view'), (0x0A, 1, 'loop'), (0x0B, 1, 'loop_count'),
    (0x0E, 1, 'cel'), (0x0F, 1, 'cel_count'), (0x16, 2, 'prev_x'), (0x18, 2, 'prev_y'),
    (0x1A, 2, 'xsize'), (0x1C, 2, 'ysize'), (0x1E, 1, 'step_size'), (0x1F, 1, 'cycle_time'),
    (0x20, 1, 'cycle_count'), (0x21, 1, 'dir'), (0x22, 1, 'motion'), (0x23, 1, 'cycle'),
    (0x24, 1, 'priority'), (0x25, 2, 'flags'), (0x27, 1, 'parm0'), (0x28, 1, 'parm1'),
    (0x29, 1, 'parm2'), (0x2A, 1, 'parm3'),
]
OBJ_POINTERS = [(0x08, 'view_ptr'), (0x10, 'cel_ptr')]
SKIP_VARS = {8, 11, 12, 13, 14}
Z_FLAG = 0x40
ERRORS = {1: "a command that isn't done yet", 2: "an unknown test", 3: "a logic that isn't there",
          4: "an object out of range", 5: "a view that isn't loaded", 6: "no such loop",
          7: "no such cel", 8: "a picture that isn't loaded", 9: "a sound that isn't loaded",
          10: "too many logics loaded", 11: "an item out of range", 12: "a string out of range",
          13: "a division by 0", 14: "no room to save what's under objects",
          15: "waiting for a key that never came"}


def run_agisim(orig, game, keys, cycles, out, saves=None, machine="tandy"):
    cmd = [sys.executable, str(orig / "tools" / "agisim.py"), "--game", str(game), "--keys", keys,
           "--cycles", str(cycles), "--dump", str(out), "--args", "-e -t" if machine == "tandy" else "-e -p"]
    if saves:
        cmd += ["--save-dir", str(saves)]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit("agisim failed:\n" + r.stdout + r.stderr)
    return [json.loads(line) for line in open(out / "state.jsonl")]


def u(b, o, n):
    return b[o] if n == 1 else b[o] | (b[o + 1] << 8)


def compare(a, c):
    """the differences between the original's record a and the Next's c"""
    out = []
    va, vc = bytes.fromhex(a['vars']), bytes.fromhex(c['vars'])
    for i in range(256):
        if i not in SKIP_VARS and va[i] != vc[i]:
            out.append('v%d: original %d, Next %d' % (i, va[i], vc[i]))
    if a['pic_crc'] != c['pic_crc']:
        out.append('picture buffer differs (CRC %08X / %08X)' % (a['pic_crc'], c['pic_crc']))
    fa, fc = bytes.fromhex(a['flags']), bytes.fromhex(c['flags'])
    for i in range(256):
        x, y = (fa[i // 8] >> (7 - i % 8)) & 1, (fc[i // 8] >> (7 - i % 8)) & 1
        if x != y:
            out.append('f%d: original %d, Next %d' % (i, x, y))
    oa, oc = bytes.fromhex(a['objects']), bytes.fromhex(c['objects'])
    if len(oa) != len(oc):
        out.append('objects: original %d, Next %d' % (len(oa) // OBJ_SIZE, len(oc) // OBJ_SIZE))
    for n in range(min(len(oa), len(oc)) // OBJ_SIZE):
        ra, rc = oa[n * OBJ_SIZE:(n + 1) * OBJ_SIZE], oc[n * OBJ_SIZE:(n + 1) * OBJ_SIZE]
        for o, size, name in OBJ_FIELDS:
            if u(ra, o, size) != u(rc, o, size):
                out.append('o%d.%s: original %d (%Xh), Next %d (%Xh)' % (n, name, u(ra, o, size), u(ra, o, size),
                                                                        u(rc, o, size), u(rc, o, size)))
        for o, name in OBJ_POINTERS:
            if bool(u(ra, o, 2)) != bool(u(rc, o, 2)):
                out.append('o%d.%s: original %s, Next %s' % (n, name, 'set' if u(ra, o, 2) else 'none',
                                                             'set' if u(rc, o, 2) else 'none'))
    return out


class Port:
    """the Next's interpreter in the model, fed what the original got"""

    def __init__(self, build, saves=None, machine="tandy"):
        self.L = run_nex.load_map(build / "main.map")
        self.nx = run_nex.Next(build / "LSL1.NEX", self.L, build / "sd" / "LSL1")
        self.nx.saves = saves
        L, nx = self.L, self.nx
        nx.m.memory[L["start_machine"]] = 2 if machine == "tandy" else 0
        nx.m.memory[L["remake_credit"]] = 0     # (the remake's extra credit box: not the PC's)
        self.in_tick = 0
        self.ay_ref, self.ay_bad = run_nex.AyRef(), None
        self.sound = []                         # (tick, C0h, byte): what went to the Tandy's chip
        nx.hooks = {L["host_wait"]: self.h_wait, L["host_key_ready"]: self.h_key_ready,
                    L["host_key_read"]: self.h_key_read, L["host_bios_ticks"]: self.h_bios_ticks,
                    L["chip_out"]: self.h_chip_out}
        for a in nx.hooks:
            nx.m.set_breakpoint(a)
        nx.m.set_breakpoint(L["agi_loop"])
        nx.stop_at = L["agi_loop"]
        nx.run(until=lambda: nx.m.pc == L["agi_loop"])
        nx.stop_at = None
        self.bios, self.pend, self.times = [], [], []
        self.abs_ticks = self.ticks_this_cycle = self.busy_calls = 0
        self.shot_wait = None
        self.shot_keys = None
        self.shot_dir = build

    # ---- memory
    def mem(self, label, n=1):
        a = self.L[label]
        return bytes(self.nx.m.memory[a:a + n])

    def addr(self, label):
        return self.L[label]

    def error(self):
        e = self.mem("agi_error", 2)
        return (e[0], e[1]) if e[0] else None

    # ---- the host
    def h_key_ready(self):
        m = self.nx.m
        if self.bios:
            m.a, m.f = 1, m.f & ~Z_FLAG
        else:
            m.a, m.f = 0, m.f | Z_FLAG

    def h_key_read(self):
        k = self.bios.pop(0) if self.bios else 0
        self.nx.m.hl = 0x4600 if k == -1 else k     # (agisim's -1: Scroll Lock, the Next's Caps Lock key)

    def h_chip_out(self):
        self.ay_check()
        self.ay_ref.byte(self.nx.m.a)
        self.sound.append((self.abs_ticks + self.in_tick, 0xC0, self.nx.m.a))   # (agisim counts a tick before it runs)
        return "on"                             # (and on into chip_out: the AYs)

    def ay_check(self):
        """the AYs as chip_out left them for the bytes before"""
        if self.sound and self.nx.ay != self.ay_ref.ay:
            self.ay_bad = self.ay_bad or "after byte %d (%02Xh): AYs %s, should be %s" % (
                len(self.sound) - 1, self.sound[-1][2], self.nx.ay, self.ay_ref.ay)

    def h_bios_ticks(self):
        if self.times:
            self.nx.m.hl = self.times.pop(0)
        else:
            print("lockstep: the Next read the BIOS time more often than the original")
            self.nx.m.hl = 1

    def h_wait(self):
        m = self.nx.m
        a = m.a
        self.nx.call(self.L["dirty_show"])     # (as host_wait does: the screen kept up to date)
        if a:
            if self.busy_calls == 0 and self.shot_wait:
                self.nx.shot(self.shot_wait)
                self.shot_wait = None
            self.busy_calls += 1
            if self.busy_calls > 200000:
                if self.shot_keys is not None:
                    self.nx.shot(self.shot_dir / "lockstep_end.png")
                self.fail(15)
                return
            if self.pend and self.abs_ticks >= self.pend[0][1]:
                if self.shot_keys is not None:          # (what the screen showed when each came)
                    self.shot_keys += 1
                    self.nx.shot(self.shot_dir / ("lockstep_key%d.png" % self.shot_keys))
                self.bios.append(self.pend.pop(0)[0])     # the key comes instead of a tick, as in agisim
                return
        self.tick()

    def tick(self):
        self.in_tick = 1
        self.nx.call(self.L["agi_tick60"])
        self.in_tick = 0
        self.ticks_this_cycle += 1
        self.abs_ticks += 1

    def fail(self, code):
        a = self.L["agi_error"]
        if not self.nx.m.memory[a]:
            self.nx.m.memory[a] = code

    # ---- a cycle
    def set_clock(self, rec):
        m, v = self.nx.m.memory, self.L["agi_ticks"]
        t = rec['clock'][0]
        m[v:v + 4] = bytes([t & 255, (t >> 8) & 255, (t >> 16) & 255, t >> 24])
        m[self.L["clock_frac"]] = rec['clock'][1]
        vars_ = bytes.fromhex(rec['vars'])
        for i in (11, 12, 13, 14):
            m[0x6900 + i] = vars_[i]

    def cycle(self):
        self.nx.call(self.L["agi_cycle"])

    def state(self, cycle):
        m = self.nx.m.memory
        vars_ = bytes(m[0x6900:0x6A00])
        fl = bytearray(32)
        for i in range(256):
            if m[0x6A00 + i]:
                fl[i // 8] |= 0x80 >> (i % 8)
        n = self.mem("agi_nobjs")[0]
        objs = bytes(m[0x6B00:0x6B00 + n * OBJ_SIZE])
        t = self.mem("agi_ticks", 4)
        return {"cycle": cycle, "room": vars_[0], "vars": vars_.hex(), "flags": bytes(fl).hex(),
                "objects": objs.hex(), "pic_crc": zlib.crc32(self.nx.buffer()),
                "clock": [int.from_bytes(t, "little"), self.mem("clock_frac")[0]]}


def patch_run_nex():
    """run_nex's Next.run, taught the hooks and a place to stop"""
    Next = run_nex.Next
    if getattr(Next, "_hooked", False):
        return
    plain = Next.run

    def run(self, seconds=None, until=None):
        hooks = getattr(self, "hooks", {})
        m = self.m
        end = None if seconds is None else self.t + int(seconds * run_nex.CPU_HZ)
        while True:
            try:
                left = None if end is None else max(0, end - self.t) / run_nex.CPU_HZ
                return plain(self, left, until)
            except AssertionError as e:
                pc = m.pc
                if pc in hooks:
                    if hooks[pc]() == "on":
                        self.step_over(pc)
                    else:
                        self.ret()
                    continue
                if pc == getattr(self, "stop_at", None):
                    return
                raise e
    Next.run = run
    Next._hooked = True


def sound_events(path, last_tick):
    """the original's writes to the Tandy's chip (port C0h), as Remake_SDL3's lockstep.py reads them"""
    out = []
    for line in open(path):
        t, port, v = line.split()
        t, port, v = int(t), int(port, 16), int(v, 16)
        if t <= last_tick and port == 0xC0:
            out.append((t, port, v))
    return out


def sound_compare(work, p, last_tick):
    p.ay_check()
    if p.ay_bad:
        print("Sound: the AYs differ from what the chip's bytes should make them,", p.ay_bad)
        return False
    port_sound = p.sound
    a = sound_events(work / "sound.txt", last_tick)
    b = [x for x in port_sound if x[0] <= last_tick]
    for i, (x, y) in enumerate(zip(a, b)):
        if x != y:
            print("Sound: write %d differs: original tick %d %02Xh, Next tick %d %02Xh" % (i, x[0], x[2], y[0], y[2]))
            return False
    if len(a) != len(b):
        print("Sound: the original wrote %d bytes to the chip, the Next %d" % (len(a), len(b)))
        return False
    print("Sound: all %d bytes to the chip match, and the AYs follow them." % len(a))
    return True


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--orig", default=str(HERE.parent.parent.parent / "Original_IBM"),
                    help="the Original_IBM folder (agisim.py in its tools)")
    ap.add_argument("--game", help="the PC game folder (default ORIG/Game_Files/Game)")
    ap.add_argument("--build", default=str(HERE.parent / "build"))
    ap.add_argument("--keys", default="", help="agisim's key script")
    ap.add_argument("--cycles", type=int, default=100, help="cycles to run after the keys")
    ap.add_argument("--work", default=None, help="where agisim's records go (default BUILD/lockstep)")
    ap.add_argument("--reuse", action="store_true", help="use agisim's last records in WORK")
    ap.add_argument("--show", type=int, default=20)
    ap.add_argument("--saves", help="a folder for saved games: the original's go in SAVES/agisim, "
                    "the Next's in SAVES/next (its LSL1 folder)")
    ap.add_argument("--seed", nargs="*", default=[], help="saved games put in both first")
    ap.add_argument("--shot-keys", action="store_true",
                    help="a screenshot each time a key comes to a wait for one (BUILD/lockstep_keyN.png)")
    ap.add_argument("--machine", default="tandy", choices=["tandy", "pc"],
                    help="tandy (default: the original's -t, as the Next plays) or pc (-p: the PC speaker, one voice)")
    ap.add_argument("--sound", action="store_true",
                    help="also compare the bytes both send to the Tandy's sound chip, tick by tick (with --machine tandy)")
    ap.add_argument("--shot", type=int, nargs="*", default=[], help="screenshots of the Next at the start of these cycles")
    a = ap.parse_args()
    orig = Path(a.orig)
    game = Path(a.game) if a.game else orig / "Game_Files" / "Game"
    build = Path(a.build)
    work = Path(a.work) if a.work else build / "lockstep"
    work.mkdir(parents=True, exist_ok=True)
    agi_saves = next_saves = None
    if a.saves:
        agi_saves = Path(a.saves).resolve() / "agisim"
        next_saves = Path(a.saves).resolve() / "next"
        for d in (agi_saves, next_saves):
            d.mkdir(parents=True, exist_ok=True)
            for f in a.seed:
                shutil.copy(f, d)
    if a.reuse and (work / "state.jsonl").exists():
        recs = [json.loads(line) for line in open(work / "state.jsonl")]
    else:
        recs = run_agisim(orig, game, a.keys, a.cycles, work, agi_saves, a.machine)

    patch_run_nex()
    p = Port(build, next_saves, a.machine)
    if a.shot_keys:
        p.shot_keys = 0
    if p.error():
        sys.exit("the Next's interpreter didn't start: error %d (%d)" % p.error())
    checked = 0
    full = [r for r in recs if not r.get("final")]
    out = open(work / "next.jsonl", "w")
    for i in range(len(recs) - 1):
        now, nxt = recs[i], recs[i + 1]
        if now.get("final"):
            break
        st = p.state(now["cycle"])
        if str(now["cycle"]) == os.environ.get("LOCKSTEP_DUMP"):
            (work / ("next_picture_%d.bin" % now["cycle"])).write_bytes(p.nx.buffer())
        out.write(json.dumps(st) + "\n")
        p.shot_wait = None
        if now["cycle"] in a.shot:
            p.nx.shot(build / ("lockstep_%d.png" % now["cycle"]))
            p.shot_wait = build / ("lockstep_%d_wait.png" % now["cycle"])   # (and when it waits for a key in it)
        diff = compare(now, st)
        if diff:
            print("Cycle %d (room %d): %d difference(s)" % (now["cycle"], now["room"], len(diff)))
            for d in diff[:a.show]:
                print("   ", d)
            print("Matched %d cycles before that." % checked)
            (work / "next_picture.bin").write_bytes(p.nx.buffer())
            return 1
        checked += 1
        p.set_clock(now)
        for e in nxt["events"]:
            if e[0] == "key":
                if e[2]:
                    p.pend.append((e[1], e[3]))
                else:
                    p.bios.append(e[1])
            elif e[0] == "time":
                p.times.append(e[1])
        p.ticks_this_cycle = 0
        p.busy_calls = 0
        p.abs_ticks = now["ticks"]
        p.cycle()
        if p.error():
            code, about = p.error()
            if code == 15 and nxt.get("final"):
                # the original's run ended mid-cycle, waiting for a key: so does the Next
                print("%d of %d cycles match; both end waiting for a key." % (checked, len(full)))
                if a.sound:
                    return 0 if sound_compare(work, p, nxt["ticks"]) else 1
                return 0
            print("The Next stopped in cycle %d (room %d): error %d, %s (%d)" %
                  (now["cycle"], now["room"], code, ERRORS.get(code, "?"), about))
            print("Matched %d cycles." % checked)
            return 1
        if not nxt.get("final"):
            while p.ticks_this_cycle < nxt["ticks"] - now["ticks"]:
                p.tick()
    print("%d of %d cycles match." % (checked, len(full)))
    if p.nx.m.memory[p.L["agi_quit"]]:
        print("The game quit (quit command) on the Next too.")
    ok = checked >= len(full) - 1
    if a.sound:
        ok = sound_compare(work, p, full[-1]["ticks"]) and ok
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
