#!/usr/bin/env python3
"""Cross-reference every LOGIC resource: rooms, exits, scoring, items, flags,
variables and parser words. Python 3.8+.

It walks the bytecode of each logic in a straight line (no need to understand
the if/else structure for this) and records what each logic does:
  * which other logics it calls and which rooms it can switch to (directly,
    or through variable 76, which LSL1's room scripts set to the room the
    player walks into; logic 0 then does the switch)
  * which pictures, views and sounds it loads
  * every change to the score (variable 3) and the maximum score (variable 7)
  * which inventory items it gives, takes or tests for
  * which flags and variables it sets or tests
  * how many said() tests it has and which word groups they use

Writes a plain-text report to ../extracted/xref.txt (gitignored; never
commit it) and prints a short summary.

Usage (run from tools/): python3 agi_xref.py [--game DIR] [--out FILE]
"""
import argparse, collections, os
from agi_resources import DEFAULT_GAME, iter_resources
from agi_commands import ACTIONS, CONDITIONS
from agi_words import load_groups
from agi_object import load_objects
from agi_logic import parse_messages

HERE = os.path.dirname(os.path.abspath(__file__))


def instructions(code):
    """Yield ('a'|'c', name, args, pc) for every action and condition, in byte order."""
    pc, in_cond = 0, False
    while pc < len(code):
        op = code[pc]
        if in_cond:
            pc += 1
            if op == 0xFF:
                in_cond = False; pc += 2; continue
            if op in (0xFC, 0xFD):
                continue
            name, types = CONDITIONS[op]
            if name == 'said':
                n = code[pc]
                ws = [code[pc + 1 + k * 2] | (code[pc + 2 + k * 2] << 8) for k in range(n)]
                yield 'c', name, ws, pc - 1
                pc += 1 + 2 * n
            else:
                yield 'c', name, list(code[pc:pc + len(types)]), pc - 1
                pc += len(types)
        elif op == 0xFF:
            in_cond = True; pc += 1
        elif op == 0xFE:
            pc += 3
        else:
            name, types = ACTIONS[op]
            yield 'a', name, list(code[pc + 1:pc + 1 + len(types)]), pc
            pc += 1 + len(types)


def analyse(res):
    code = res[2:2 + (res[0] | (res[1] << 8))]
    r = collections.defaultdict(set)
    r['score'] = []; r['said'] = []
    last_assign = {}
    for kind, name, a, pc in instructions(code):
        if kind == 'c':
            if name == 'said':
                r['said'].append(tuple(a))
            elif name in ('isset',):
                r['flag_test'].add(a[0])
            elif name in ('has', 'obj.in.room'):
                r['item_test'].add(a[0])
            elif name in ('equaln', 'lessn', 'greatern', 'equalv', 'lessv', 'greaterv'):
                r['var_test'].add(a[0])
            continue
        if name in ('set', 'reset', 'toggle'):
            r['flag_set'].add(a[0])
        elif name in ('assignn', 'assignv', 'addn', 'addv', 'subn', 'subv', 'increment', 'decrement',
                      'mul.n', 'mul.v', 'div.n', 'div.v', 'random'):
            v = a[-1] if name == 'random' else a[0]
            r['var_set'].add(v)
            if name == 'assignn':
                last_assign[a[0]] = a[1]
            if v == 3:
                r['score'].append((name, a[1] if len(a) > 1 else 1))
            if name == 'assignn' and a[0] == 76:      # LSL1 convention: v76 = room to walk into
                r['exits'].add(a[1])
            if name == 'assignn' and a[0] == 7:
                r['max_score'].add(a[1])
        elif name == 'new.room':
            r['rooms'].add(a[0])
        elif name == 'new.room.v':
            r['rooms_v'].add(a[0])
        elif name == 'call':
            r['calls'].add(a[0])
        elif name in ('load.logics',):
            r['loads'].add(a[0])
        elif name in ('load.pic', 'draw.pic'):
            r['pics_v'].add(a[0])
            if a[0] in last_assign:
                r['pics'].add(last_assign[a[0]])
        elif name == 'load.view':
            r['views'].add(a[0])
        elif name in ('load.sound', 'sound'):
            r['sounds'].add(a[0])
        elif name in ('get', 'drop', 'put'):
            r['item_' + name].add(a[0])
    return r


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--game', default=DEFAULT_GAME)
    ap.add_argument('--out', default=os.path.join(HERE, '..', 'extracted', 'xref.txt'))
    a = ap.parse_args()
    groups = load_groups(a.game)
    _, items = load_objects(a.game)
    word = lambda g: groups.get(g, ['#%d' % g])[0] if g not in (1, 9999) else ('anyword' if g == 1 else 'rol')
    item = lambda i: items[i][0] if i < len(items) else '#%d' % i
    lines, total_score, flag_users, var_users = [], 0, collections.defaultdict(set), collections.defaultdict(set)
    word_use = collections.Counter()
    maxes = set()
    for n, vol, ofs, res in iter_resources(a.game, 'logic'):
        r = analyse(res)
        maxes.update(r['max_score'])
        msgs = parse_messages(res)
        pts = sum(v for op, v in r['score'] if op == 'addn')
        total_score += pts
        for f in r['flag_set'] | r['flag_test']:
            flag_users[f].add(n)
        for v in r['var_set'] | r['var_test']:
            var_users[v].add(n)
        for s in r['said']:
            word_use.update(s)
        L = lines.append
        L('== Logic %d  (%d bytes, %d messages, %d said() tests)' % (n, len(res), len(msgs), len(r['said'])))
        for key, label in (('exits', 'exits (v76)'), ('rooms', 'goes to rooms'), ('rooms_v', 'goes to room in var'), ('calls', 'calls logics'),
                           ('loads', 'loads logics'), ('pics', 'pictures'), ('views', 'views'), ('sounds', 'sounds')):
            if r[key]:
                L('   %-20s %s' % (label, ' '.join(str(x) for x in sorted(r[key]))))
        if r['score']:
            L('   %-20s %s  (adds %d)' % ('score changes', ' '.join('%s %s' % s for s in r['score']), pts))
        if r['max_score']:
            L('   %-20s %s' % ('max score', ' '.join(map(str, r['max_score']))))
        for key, label in (('item_get', 'gives items'), ('item_drop', 'takes items'), ('item_put', 'moves items'),
                           ('item_test', 'tests items')):
            if r[key]:
                L('   %-20s %s' % (label, ', '.join(item(i) for i in sorted(r[key]))))
        if r['said']:
            L('   %-20s %s' % ('phrases', '; '.join(' '.join(word(w) for w in s) for s in r['said'])))
        L('')
    L('== Flags: flag -> logics that set or test it')
    for f in sorted(flag_users):
        L('   f%-4d %s' % (f, ' '.join(map(str, sorted(flag_users[f])))))
    L('')
    L('== Variables: variable -> logics that set or test it')
    for v in sorted(var_users):
        L('   v%-4d %s' % (v, ' '.join(map(str, sorted(var_users[v])))))
    L('')
    L('== Word groups by how often said() uses them')
    for g, c in word_use.most_common():
        L('   %4d x  %-6d %s' % (c, g, ', '.join(groups.get(g, ['?']))))
    os.makedirs(os.path.dirname(os.path.abspath(a.out)), exist_ok=True)
    open(a.out, 'w', encoding='utf-8').write('\n'.join(lines) + '\n')
    print('Wrote', os.path.abspath(a.out))
    print('Score added by addn on v3 across all logics: %d' % total_score)
    print('%d flags and %d variables used' % (len(flag_users), len(var_users)))
    print('Max score set by the game: %s' % (', '.join(sorted({str(x) for x in maxes})) or 'none found'))


if __name__ == '__main__':
    main()
