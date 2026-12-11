#!/usr/bin/env python3
"""Run the original interpreter (under agisim.py) and the port (lslrun) on
the same keys, and compare their state at the start of every cycle.

TL;DR:
    python3 test/lockstep.py --game ../Original_IBM/Game_Files/Game \
        --keys "{wait 60}{enter}{wait 60}30{enter}" --cycles 200

What is compared: all 256 variables, all 256 flags and every animated
object's record, cycle by cycle. Left out: v8 (free memory, which depends
on how the original laid out its memory), and the object fields that are
pointers into that memory. The clock (v11-v14) comes from the original,
since it's time passing outside the game.

It needs Unicorn (pip install unicorn) for agisim, and lslrun built (see
README.md). Python 3.8+.
"""
import argparse
import json
import os
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)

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
# Pointer fields: present (non-zero) or not is compared, not the value.
OBJ_POINTERS = [(0x08, 'view_ptr'), (0x10, 'cel_ptr')]
SKIP_VARS = {8, 11, 12, 13, 14}


DISPLAYS = {'ega': ('-e', 3), 'rgb': ('-r', 1), 'comp': ('-c', 0), 'herc': ('-h', 2)}


def run_agisim(game, keys, cycles, out, save_dir=None, args='-e'):
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(game)), '..', 'tools'))
    tools = os.path.normpath(os.path.join(os.path.abspath(game), '..', '..', 'tools'))
    cmd = [sys.executable, os.path.join(tools, 'agisim.py'), '--game', game, '--keys', keys,
           '--cycles', str(cycles), '--dump', out, '--args=' + args]
    if save_dir:
        cmd += ['--save-dir', save_dir]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit('agisim failed:\n' + r.stdout + r.stderr)
    return [json.loads(l) for l in open(os.path.join(out, 'state.jsonl'))]


def write_replay(recs, path):
    with open(path, 'w') as f:
        for r in recs:
            if r.get('final') and r.get('waiting') is False:
                continue        # it stopped at a cycle start: nothing more to replay
            v = bytes.fromhex(r['vars'])
            # The final record is the middle of a cycle: its keys only.
            f.write('C %d %d %d %d %d %d %d %d\n' % (-1 if r.get('final') else r['cycle'], r['ticks'], r['clock'][0], r['clock'][1],
                                                    v[11], v[12], v[13], v[14]))
            for e in r['events']:
                if e[0] == 'key':
                    f.write('K %d %d %d\n' % (e[1], e[2], e[3]))
                elif e[0] == 'time':
                    f.write('T %d\n' % e[1])


def u(b, o, n):
    return b[o] if n == 1 else b[o] | (b[o + 1] << 8)


def compare(a, c):
    """Differences between the original's record a and the port's c."""
    out = []
    va, vc = bytes.fromhex(a['vars']), bytes.fromhex(c['vars'])
    for i in range(256):
        if i not in SKIP_VARS and va[i] != vc[i]:
            out.append('v%d: original %d, port %d' % (i, va[i], vc[i]))
    if 'pic_crc' in a and 'pic_crc' in c and a['pic_crc'] != c['pic_crc']:
        out.append('picture buffer differs (CRC %08X / %08X)' % (a['pic_crc'], c['pic_crc']))
    fa, fc = bytes.fromhex(a['flags']), bytes.fromhex(c['flags'])
    for i in range(256):
        x, y = (fa[i // 8] >> (7 - i % 8)) & 1, (fc[i // 8] >> (7 - i % 8)) & 1
        if x != y:
            out.append('f%d: original %d, port %d' % (i, x, y))
    oa, oc = bytes.fromhex(a['objects']), bytes.fromhex(c['objects'])
    if len(oa) != len(oc):
        out.append('object count: original %d, port %d' % (len(oa) // OBJ_SIZE, len(oc) // OBJ_SIZE))
    for n in range(min(len(oa), len(oc)) // OBJ_SIZE):
        ra, rc = oa[n * OBJ_SIZE:(n + 1) * OBJ_SIZE], oc[n * OBJ_SIZE:(n + 1) * OBJ_SIZE]
        for o, size, name in OBJ_FIELDS:
            if u(ra, o, size) != u(rc, o, size):
                out.append('o%d.%s: original %d (%Xh), port %d (%Xh)' % (n, name, u(ra, o, size), u(ra, o, size),
                                                                       u(rc, o, size), u(rc, o, size)))
        for o, name in OBJ_POINTERS:
            if bool(u(ra, o, 2)) != bool(u(rc, o, 2)):
                out.append('o%d.%s: original %s, port %s' % (n, name, 'set' if u(ra, o, 2) else 'none',
                                                             'set' if u(rc, o, 2) else 'none'))
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--game', default=os.path.join(ROOT, '..', 'Original_IBM', 'Game_Files', 'Game'))
    ap.add_argument('--keys', default='', help='agisim key script')
    ap.add_argument('--cycles', type=int, default=100, help='cycles to run after the keys')
    ap.add_argument('--lslrun', default=os.path.join(ROOT, 'build', 'lslrun'))
    ap.add_argument('--work', default=os.path.join(ROOT, 'build', 'lockstep'))
    ap.add_argument('--show', type=int, default=20, help='differences to list (default 20)')
    ap.add_argument('--saves', help='folder for saved games: the original uses SAVES/agisim, '
                    'the port SAVES/port (its C: drive, so files go in SAVES/port/sierra)')
    ap.add_argument('--display', default='ega', choices=sorted(DISPLAYS),
                    help='display: ega (default), rgb (CGA RGB, -r), comp (CGA composite), herc (Hercules)')
    ap.add_argument('--screen', action='store_true',
                    help='Hercules only: also compare the screen where the run stops, dot for dot '
                         '(writes screen_diff.png in the work folder: red = only the original, '
                         'green = only the port)')
    ap.add_argument('--machine', default='pc', choices=['pc', 'tandy'],
                    help='pc (default, -p: PC speaker) or tandy (-t: the 3-voice sound chip)')
    ap.add_argument('--sound', action='store_true',
                    help='also compare what both write to the sound hardware, tick by tick')
    ap.add_argument('--seed', nargs='*', default=[], help='saved games to put in both save folders first')
    a = ap.parse_args()
    a.work = os.path.abspath(a.work)
    a.lslrun = os.path.abspath(a.lslrun)
    a.game = os.path.abspath(a.game)
    os.makedirs(a.work, exist_ok=True)

    env = dict(os.environ)
    agi_saves = None
    if a.saves:
        agi_saves = os.path.abspath(os.path.join(a.saves, 'agisim'))
        port_saves = os.path.abspath(os.path.join(a.saves, 'port'))
        for d in (agi_saves, os.path.join(port_saves, 'sierra')):
            os.makedirs(d, exist_ok=True)
            for f in a.seed:
                shutil.copy(f, d)
        env['LSLRUN_SAVES'] = port_saves
    env['LSLRUN_DISPLAY'] = str(DISPLAYS[a.display][1])
    env['LSLRUN_MACHINE'] = '2' if a.machine == 'tandy' else '0'
    if a.sound:
        env['LSLRUN_SOUND'] = os.path.join(a.work, 'port_sound.txt')
    args = DISPLAYS[a.display][0] + (' -t' if a.machine == 'tandy' else ' -p')
    orig = run_agisim(a.game, a.keys, a.cycles, os.path.join(a.work, 'agisim'), agi_saves, args)
    replay = os.path.join(a.work, 'replay.txt')
    write_replay(orig, replay)
    port_out = os.path.join(a.work, 'port.jsonl')
    if a.screen:
        env['LSLRUN_SHOT'] = 'end'
    r = subprocess.run([a.lslrun, a.game, replay, port_out], capture_output=True, text=True, env=env,
                       cwd=a.work)
    port = [json.loads(l) for l in open(port_out)] if os.path.exists(port_out) else []

    by_cycle = {p['cycle']: p for p in port}
    checked = 0
    full = [r for r in orig if not r.get('final')]
    for rec in full:
        p = by_cycle.get(rec['cycle'])
        if p is None:
            break
        diff = compare(rec, p)
        if diff:
            print('Cycle %d (room %d): %d difference(s)' % (rec['cycle'], rec['room'], len(diff)))
            for d in diff[:a.show]:
                print('   ', d)
            print('Matched %d cycles before that.' % checked)
            if r.stderr:
                print(r.stderr.strip())
            return 1
        checked += 1
    print('%d of %d cycles match.' % (checked, len(full)))
    if r.stderr:
        print(r.stderr.strip())
    ok = checked == len(full)
    if a.screen:
        ok = screen_compare(a.work) and ok
    if a.sound:
        ok = sound_compare(a.work, a.machine, orig[-1]['ticks']) and ok
    return 0 if ok else 1


def sound_events(path, pc, last_tick):
    """(tick, port, value) lines, without what doesn't make sound: the
    timer set-up (43h 36h), the Tandy's sound enable (61h with 60h), and on
    a PC the writes to the chip port, which has no chip behind it."""
    out = []
    for line in open(path):
        t, port, v = line.split()
        t, port, v = int(t), int(port, 16), int(v, 16)
        if t > last_tick or (port == 0x43 and v != 0xB6):
            continue
        if port == 0x61:
            if v & 0x60:
                continue
            v &= 3
        if pc and port == 0xC0:
            continue
        out.append((t, port, v))
    return out


def sound_compare(work, machine, last_tick):
    pc = machine == 'pc'
    a = sound_events(os.path.join(work, 'agisim', 'sound.txt'), pc, last_tick)
    b = sound_events(os.path.join(work, 'port_sound.txt'), pc, last_tick)
    for i, (x, y) in enumerate(zip(a, b)):
        if x != y:
            print('Sound: write %d differs: original tick %d port %02Xh = %02Xh, port tick %d port %02Xh = %02Xh'
                  % (i, x[0], x[1], x[2], y[0], y[1], y[2]))
            return False
    if len(a) != len(b):
        print('Sound: the original wrote %d times, the port %d' % (len(a), len(b)))
        return False
    print('Sound: all %d writes match.' % len(a))
    return True


def screen_compare(work):
    """The original's Hercules page (agisim vram.bin: 4 banks of 2000h, 90
    bytes a line) against the port's screen (port_screen_end.pgm)."""
    vram = open(os.path.join(work, 'agisim', 'vram.bin'), 'rb').read()
    pgm = open(os.path.join(work, 'port_screen_end.pgm'), 'rb').read()
    head = pgm.split(b'\n', 3)
    w, h = map(int, head[1].split())
    pix = head[3]
    if (w, h) != (720, 348):
        print('Screen: the port shows %dx%d, not Hercules 720x348' % (w, h))
        return False
    diff = []
    out = bytearray(w * h * 3)
    for y in range(h):
        base = (y & 3) * 0x2000 + (y >> 2) * 90
        for x in range(w):
            o = 1 if vram[base + (x >> 3)] & (0x80 >> (x & 7)) else 0
            p = 1 if pix[y * w + x] else 0
            i = (y * w + x) * 3
            if o != p:
                diff.append((x, y))
                out[i:i + 3] = b'\xff\x00\x00' if o else b'\x00\xff\x00'
            elif o:
                out[i:i + 3] = b'\x80\x80\x80'
    with open(os.path.join(work, 'screen_diff.ppm'), 'wb') as f:
        f.write(b'P6\n%d %d\n255\n' % (w, h) + bytes(out))
    if diff:
        ys = sorted(set(y for _, y in diff))
        print('Screen: %d dots differ, on lines %d-%d (see screen_diff.ppm)' % (len(diff), ys[0], ys[-1]))
        return False
    print('Screen: all 720x348 dots match.')
    return True


if __name__ == '__main__':
    sys.exit(main())
