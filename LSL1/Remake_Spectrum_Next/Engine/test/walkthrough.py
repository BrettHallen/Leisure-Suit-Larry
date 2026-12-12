#!/usr/bin/env python3
"""Turn a walkthrough (one step a line) into a key script for lockstep.py.

TL;DR: python3 test/walkthrough.py test/walkthrough1.txt test/walkthrough1.keys

It plays the steps in agisim (the original under emulation), one at a time,
and prints what each step showed (room, score, Ego, money, the boxes). After
a step it clears message boxes itself: while the game waits for a key, Enter.
What it typed, waits and Enters included, goes into the key script, so
lockstep.py (one agisim run on the whole script) plays exactly the same game.

The steps file:
  a line           typed as is ({enter}, {wait 40}, {f4}... as in agisim),
                   then boxes cleared
  !line            typed, boxes not cleared (for a reply that must come at once)
  ?line            boxes cleared first, then typed
  line >> a | b    also: answers for the next get.string prompts (the phone)
  # ...            a comment
"""
import argparse
import sys
from pathlib import Path

ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
ap.add_argument('steps')
ap.add_argument('keys', help='the key script to write')
ap.add_argument('--orig', default=str(Path(__file__).resolve().parents[3] / 'Original_IBM'),
                help='the Original_IBM folder (agisim.py in its tools)')
ap.add_argument('--saves', help='folder for saved games (put a seed save in it first for part 2)')
ap.add_argument('--show-from', type=int, default=0, help='print steps from this one on')
ap.add_argument('--machine', choices=('tandy', 'pc'), default='tandy')
a = ap.parse_args()
sys.path.insert(0, str(Path(a.orig) / 'tools'))
import agisim  # noqa: E402

s = agisim.AgiSim(str(Path(a.orig) / 'Game_Files' / 'Game'),
                  args='-e -t' if a.machine == 'tandy' else '-e -p', save_dir=a.saves)
steps = [l for l in open(a.steps).read().split('\n') if l.strip() and not l.startswith('#')]
script, answers = [], []


def play(keys):
    """agisim's play() without its flush of typed keys at the end"""
    i = 0
    while i < len(keys):
        if keys[i] == '{':
            j = keys.index('}', i)
            cmd = keys[i + 1:j].split()
            i = j + 1
            if cmd[0] in ('wait', 'cycles'):
                for _ in range(int(cmd[1])):
                    s.run(cycles=1)
                    if cmd[0] == 'wait' and s.waiting:
                        break
            else:
                s.press(cmd[0])
        else:
            s.press(keys[i])
            i += 1


def go(keys):
    script.append(keys)
    play(keys)
    while s.pending_scans:              # the flush, as script steps
        script.append('{wait 1}')
        play('{wait 1}')


def blank():
    s.text = [[' '] * 40 for _ in range(25)]


i = 0
try:
    for i, line in enumerate(steps):
        blank()
        raw = line.startswith('!')
        line, _, ans = line.partition(' >> ')
        if ans:
            answers[:] = [x.strip() for x in ans.split('|')]
        if line.startswith('?'):
            line = line[1:]
            for _ in range(10):
                go('{wait 3}')
                if not s.waiting:
                    break
                go('{enter}')
        go(line[1:] if raw else line)
        shown = []
        for _ in range(0 if raw else 40):
            go('{wait 40}')
            if not s.waiting:
                break
            shown.append([''.join(r).rstrip() for r in s.text if ''.join(r).strip()])
            others = any(''.join(r).strip() for k, r in enumerate(s.text) if k not in (0, 23))
            prompt = bool(''.join(s.text[23]).strip()) and not others
            blank()
            if prompt and answers:
                shown[-1].append('<typed %s>' % answers[0])
                go(answers.pop(0) + '{enter}')
            else:
                go('{enter}')
        if i >= a.show_from:
            o = s.objects()
            print('--- [%d] %s\n    room %d score %d ego %d,%d money %d cycle %d' % (
                i, line[:70], s.var(0), s.var(3), o[3] | o[4] << 8, o[5] | o[6] << 8, s.var(90), s.cycles))
            for b in shown:
                print('    ' + ' / '.join(x.strip() for x in b if 'Score:' not in x and x.strip() not in (']_', '_')))
except agisim.Halt as e:
    print('agisim stopped (%s) at step %d: %s' % (e, i, steps[i][:60]))
open(a.keys, 'w').write(''.join(script))
print('%s: %d cycles' % (a.keys, s.cycles))
