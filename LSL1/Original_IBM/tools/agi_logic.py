#!/usr/bin/env python3
"""Decompile AGI v2 LOGIC resources into readable, C-like scripts. Python 3.8+.

A logic resource is:
  2 bytes   little-endian length of the bytecode (= where the messages start,
            counted from byte 2)
  bytecode
  messages: 1 byte count, 2 bytes "end of text" pointer, then one 2-byte
            pointer per message (message 1 first; 0 = unused), then the text.
            Pointers count from the byte after the count. Everything after
            the pointer table is XORed with the repeating text "Avis Durgan".

Bytecode:
  00            return (end of this logic for this cycle)
  01..AD        an action command; its arguments follow, one byte each
  FF ... FF ll ll
                "if": conditions up to the second FF, then a 16-bit
                little-endian length of the block to run when they are true
  FE ll ll      goto, signed 16-bit offset from the next instruction. A goto
                as the last thing in an if block, jumping forwards, is how the
                compiler wrote "else"
  inside conditions: FD = "not" before the next test, FC = start/end of an
                "or" group, said() is followed by a word count and 16-bit
                word group numbers.

Output goes to a folder you choose (default ../extracted/logic, which is
gitignored). Never commit it: it is derived from the game data.

Usage (run from tools/):
  python3 agi_logic.py [--game DIR] [--out DIR] [N ...]   decompile all or some logics
  python3 agi_logic.py --verify [--agidata FILE]          check the command table
                                                          against AGIDATA.OVL
"""
import argparse, os, sys
from agi_resources import DEFAULT_GAME, iter_resources, _find
from agi_commands import ACTIONS, CONDITIONS, SYSTEM_VARS, SYSTEM_FLAGS
from agi_words import load_groups
from agi_object import load_objects

KEY = b'Avis Durgan'
HERE = os.path.dirname(os.path.abspath(__file__))


def parse_messages(res):
    """Return {message number: text} for a logic resource."""
    start = 2 + (res[0] | (res[1] << 8))
    count = res[start]
    base = start + 1
    tbl = base + 2
    text_start = tbl + count * 2
    plain = bytearray(res[:text_start]) + bytes(
        b ^ KEY[i % len(KEY)] for i, b in enumerate(res[text_start:]))
    msgs = {}
    for n in range(1, count + 1):
        p = plain[tbl + (n - 1) * 2] | (plain[tbl + (n - 1) * 2 + 1] << 8)
        if p == 0:
            continue
        a = base + p
        e = plain.find(0, a)
        msgs[n] = plain[a:e if e >= 0 else len(plain)].decode('latin-1')
    return msgs


def s16(lo, hi):
    v = lo | (hi << 8)
    return v - 0x10000 if v & 0x8000 else v


class Decompiler:
    def __init__(self, res, msgs, words, items, names=True):
        self.code = res[2:2 + (res[0] | (res[1] << 8))]
        self.msgs, self.words, self.items, self.names = msgs, words, items, names
        self.labels = {}
        self.out = []
        self.used = {'v': set(), 'f': set(), 'm': set(), 'i': set(), 'w': set()}

    # ---- argument formatting
    def var(self, n):
        self.used['v'].add(n)
        return SYSTEM_VARS[n] if self.names and n in SYSTEM_VARS else 'v%d' % n

    def arg(self, t, n):
        if t == 'v':
            return self.var(n)
        if t == 'f':
            self.used['f'].add(n)
            return SYSTEM_FLAGS[n] if self.names and n in SYSTEM_FLAGS else 'f%d' % n
        if t == 'm':
            self.used['m'].add(n)
            if n in self.msgs:
                return '"%s"' % self.msgs[n].replace('\\', '\\\\').replace('"', '\\"').replace('\n', '\\n')
            return 'm%d' % n
        if t == 'i':
            self.used['i'].add(n)
            if n < len(self.items):
                return '"%s"' % self.items[n][0].replace('"', '\\"')
            return 'i%d' % n
        if t == 'o':
            return 'ego' if n == 0 else 'o%d' % n
        return {'s': 's%d', 'c': 'c%d', 'w': 'w%d'}.get(t, '%d') % n

    def word(self, g):
        self.used['w'].add(g)
        if g == 1:
            return '"anyword"'
        if g == 9999:
            return '"rol"'
        w = self.words.get(g)
        return '"%s"' % w[0] if w else '%d' % g

    # ---- conditions
    def cond(self, pc):
        """Parse FF ... FF. Return (text, pc after the closing FF)."""
        terms, group, neg = [], None, False
        c = self.code
        while True:
            op = c[pc]; pc += 1
            if op == 0xFF:
                break
            if op == 0xFD:
                neg = not neg; continue
            if op == 0xFC:
                if group is None:
                    group = []
                else:
                    terms.append('(' + ' || '.join(group) + ')' if len(group) > 1 else group[0] if group else 'true')
                    group = None
                continue
            name, types = CONDITIONS[op]
            if name == 'said':
                n = c[pc]; pc += 1
                ws = [self.word(c[pc + k * 2] | (c[pc + k * 2 + 1] << 8)) for k in range(n)]
                pc += n * 2
                t = 'said(%s)' % ', '.join(ws)
            else:
                a = list(c[pc:pc + len(types)]); pc += len(types)
                ops = {'equaln': '==', 'equalv': '==', 'lessn': '<', 'lessv': '<', 'greatern': '>', 'greaterv': '>'}
                if name in ops:
                    rhs = self.var(a[1]) if name.endswith('v') else str(a[1])
                    t = '%s %s %s' % (self.var(a[0]), ops[name], rhs)
                    if neg:
                        t = '%s %s %s' % (self.var(a[0]), {'==': '!=', '<': '>=', '>': '<='}[ops[name]], rhs)
                        neg = False
                else:
                    t = '%s(%s)' % (name, ', '.join(self.arg(ty, x) for ty, x in zip(types, a)))
            if neg:
                t = '!' + t; neg = False
            (group if group is not None else terms).append(t)
        return ' && '.join(terms) or 'true', pc

    # ---- actions
    def action(self, pc):
        op = self.code[pc]
        name, types = ACTIONS[op]
        a = list(self.code[pc + 1:pc + 1 + len(types)])
        pc += 1 + len(types)
        simple = {
            'increment': '{0}++', 'decrement': '{0}--',
            'assignn': '{0} = {1n}', 'assignv': '{0} = {1}', 'addn': '{0} += {1n}', 'addv': '{0} += {1}',
            'subn': '{0} -= {1n}', 'subv': '{0} -= {1}', 'mul.n': '{0} *= {1n}', 'mul.v': '{0} *= {1}',
            'div.n': '{0} /= {1n}', 'div.v': '{0} /= {1}',
            'lindirectv': '*{0} = {1}', 'lindirectn': '*{0} = {1n}', 'rindirect': '{0} = *{1}',
        }
        if name in simple:
            x = self.var(a[0]); y = self.var(a[1]) if types[1:] == 'v' else ''
            return simple[name].format(x, y, **{'1n': a[1] if len(a) > 1 else ''}) + ';', pc
        return '%s(%s);' % (name, ', '.join(self.arg(t, x) for t, x in zip(types, a))), pc

    # ---- structure
    def find_labels(self):
        """First pass: mark goto targets that are not plain "else" jumps."""
        self._walk(0, len(self.code), collect=True)

    def _skip_cond(self, pc):
        """Return the pc just after the closing FF of a condition list starting at pc."""
        c = self.code
        while c[pc] != 0xFF:
            op = c[pc]; pc += 1
            if op in (0xFC, 0xFD):
                continue
            pc += 1 + 2 * c[pc] if CONDITIONS[op][0] == 'said' else len(CONDITIONS[op][1])
        return pc + 1

    def _fits(self, pc, end):
        """True if the code from pc to end is a self-contained run of statements,
        i.e. no if block inside it runs past end. Sierra's compiler sometimes
        used a plain goto that looks like an "else" but jumps into the middle
        of a block; those must stay as gotos or code would be printed twice."""
        c = self.code
        while pc < end:
            op = c[pc]
            if op == 0xFF:
                pc = self._skip_cond(pc + 1)
                pc += 2 + (c[pc] | (c[pc + 1] << 8))
                if pc > end:
                    return False
            elif op == 0xFE:
                pc += 3
            elif op == 0:
                pc += 1
            elif op < len(ACTIONS):
                pc += 1 + len(ACTIONS[op][1])
            else:
                pc += 1
        return pc == end

    def _walk(self, pc, end, depth=0, collect=False):
        c = self.code
        while pc < end:
            if not collect and pc in self.labels:
                self.out.append('%s:' % self.labels[pc])
            op = c[pc]
            ind = '    ' * (depth + 1)
            if op == 0xFF:
                text, pc = self.cond(pc + 1)
                ln = c[pc] | (c[pc + 1] << 8)
                body, bend = pc + 2, pc + 2 + ln
                els = None
                if ln >= 3 and c[bend - 3] == 0xFE:
                    tgt = bend + s16(c[bend - 2], c[bend - 1])
                    if bend <= tgt <= end and self._fits(bend, tgt):
                        els = tgt
                if not collect:
                    self.out.append('%sif (%s) {' % (ind, text))
                self._walk(body, bend - 3 if els is not None else bend, depth + 1, collect)
                if els is not None:
                    if not collect:
                        self.out.append('%s} else {' % ind)
                    self._walk(bend, els, depth + 1, collect)
                    pc = els
                else:
                    pc = bend
                if not collect:
                    self.out.append('%s}' % ind)
            elif op == 0xFE:
                tgt = pc + 3 + s16(c[pc + 1], c[pc + 2])
                if collect:
                    self.labels.setdefault(tgt, 'Label%d' % (len(self.labels) + 1))
                else:
                    self.out.append('%sgoto %s;' % (ind, self.labels[tgt]))
                pc += 3
            elif op == 0x00:
                if not collect:
                    self.out.append('%sreturn;' % ind)
                pc += 1
            elif op < len(ACTIONS):
                text, pc = self.action(pc)
                if not collect:
                    self.out.append(ind + text)
            else:
                if not collect:
                    self.out.append('%s// unknown byte 0x%02X at 0x%04X' % (ind, op, pc))
                pc += 1
        if not collect and end in self.labels and depth == 0:
            self.out.append('%s:' % self.labels[end])

    def run(self):
        self.find_labels()
        self._walk(0, len(self.code))
        return self.out


def decompile(res, words, items, names=True):
    msgs = parse_messages(res)
    d = Decompiler(res, msgs, words, items, names)
    body = d.run()
    lines = body + ['', '// Messages'] + ['#message %d "%s"' % (n, msgs[n].replace('"', '\\"').replace('\n', '\\n'))
                                          for n in sorted(msgs)]
    return lines, d


def verify(agidata):
    d = open(agidata, 'rb').read()
    bad = 0
    for base, tab, lab in ((0x061D, ACTIONS, 'action'), (0x08F5, CONDITIONS, 'condition')):
        for i, (n, t) in enumerate(tab):
            argc = d[base + i * 4 + 2]
            if t != '*' and argc != len(t):
                print('%s %d %s: we expect %d args, interpreter says %d' % (lab, i, n, len(t), argc)); bad += 1
    print('%d actions, %d conditions checked, %d mismatches' % (len(ACTIONS), len(CONDITIONS), bad))
    return bad == 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n')[0])
    ap.add_argument('--game', default=DEFAULT_GAME)
    ap.add_argument('--out', default=os.path.join(HERE, '..', 'extracted', 'logic'))
    ap.add_argument('--raw-names', action='store_true', help='use v0/f0 instead of system names')
    ap.add_argument('--verify', action='store_true')
    ap.add_argument('--agidata', default=None)
    ap.add_argument('numbers', nargs='*', type=int)
    a = ap.parse_args()
    if a.verify:
        sys.exit(0 if verify(a.agidata or _find(a.game, 'AGIDATA.OVL')) else 1)
    groups = load_groups(a.game)
    _, items = load_objects(a.game)
    os.makedirs(a.out, exist_ok=True)
    for n, vol, ofs, res in iter_resources(a.game, 'logic'):
        if a.numbers and n not in a.numbers:
            continue
        lines, _ = decompile(res, groups, items, not a.raw_names)
        path = os.path.join(a.out, 'logic%03d.txt' % n)
        with open(path, 'w', encoding='utf-8') as f:
            f.write('// Logic %d (VOL.%d @ 0x%05X, %d bytes) - decompiled by agi_logic.py\n' % (n, vol, ofs, len(res)))
            f.write('\n'.join(lines) + '\n')
    print('Wrote decompiled logics to', os.path.abspath(a.out))


if __name__ == '__main__':
    main()
