#!/usr/bin/env python3
"""Make a playable copy of the Source 1 (1987 disk) Leisure Suit Larry 1 game,
so it runs in DOSBox without the original key disk. Python 3.8+, stdlib only.

How the protection works (SIERRA.COM, "LOADER v3.0"):
  * At CS:03C1 the loader calls the key-disk check (CS:07F2). It runs
    A:CPC.COM, reads the protected disk, and copies a 128-byte key to CS:0141.
  * The key decrypts the AGI interpreter (CS:09F4: XOR each 128-byte block,
    rotating the key right one bit per block).
  * Without the key disk, CS:0141 holds 128 'k' placeholder bytes.

The Source 2 copy (from the Internet Archive) is already cracked: its loader
has the check call replaced by NOPs and the real key filled in. This tool
does the same to a copy of Source 1's loader, taking the key from your own
Source 2 loader. The original files are never changed.

Usage (run from this folder):
  python3 patch_loader.py [SOURCE1_GAME] [SOURCE2_LOADER] [OUT_DIR]
  python3 patch_loader.py --in-place [SOURCE1_GAME] [SOURCE2_LOADER]
Defaults: ../Game_Files/Game  ../Source2/SIERRA.COM  ../Game_Files/Play

--in-place patches SIERRA.COM and LL.COM in the game folder itself (this is
how Brett's own Game_Files/Game is set up). A loader that is already patched is
left alone. Disk1/SIERRA.COM, as extracted by extract_disk.py, stays the
unpatched original for reference.
"""
import os, shutil, sys

CALL_OFS = 0x3C1 - 0x100          # file offset of "call 07F2"
CALL_BYTES = bytes.fromhex('e82e04')
KEY_OFS = 0x141 - 0x100           # file offset of the 128-byte key
S2_KEY_OFS = 0x141 - 0x100        # same place in Source 2's loader

def decrypt(data, key):
    """The loader's AGI decryption (CS:09F4), for checking the result."""
    k = list(key); out = bytearray(data)
    c = 0  # the RCR carry runs on from one 128-byte block into the next
    for b in range(0, len(out), 128):
        for i in range(128):
            if b + i < len(out):
                out[b + i] ^= k[i]
            nc = k[i] & 1; k[i] = (k[i] >> 1) | (c << 7); c = nc
        if c:
            k[0] |= 0x80
    return bytes(out)

def main():
    a = sys.argv[1:]
    in_place = '--in-place' in a
    a = [x for x in a if x != '--in-place']
    game = a[0] if len(a) > 0 else '../Game_Files/Game'
    s2 = a[1] if len(a) > 1 else '../Source2/SIERRA.COM'
    out = a[2] if len(a) > 2 else '../Game_Files/Play'

    loader = bytearray(open(os.path.join(game, 'SIERRA.COM'), 'rb').read())
    if loader[CALL_OFS:CALL_OFS + 3] == b'\x90\x90\x90' and loader[KEY_OFS:KEY_OFS + 128] != b'k' * 128:
        print(game, 'already has the patched loader; nothing to do.')
        return
    if loader[CALL_OFS:CALL_OFS + 3] != CALL_BYTES or loader[KEY_OFS:KEY_OFS + 128] != b'k' * 128:
        sys.exit('SIERRA.COM is not the unpatched 1987 LOADER v3.0 this tool expects.')
    key = open(s2, 'rb').read()[S2_KEY_OFS:S2_KEY_OFS + 128]

    agi = decrypt(open(os.path.join(game, 'AGI'), 'rb').read(), key)
    if b'Game Interpreter' not in agi[:0x400]:
        sys.exit('The key from %s does not decrypt this AGI file.' % s2)

    loader[CALL_OFS:CALL_OFS + 3] = b'\x90\x90\x90'
    loader[KEY_OFS:KEY_OFS + 128] = key

    if in_place:
        for name in ('SIERRA.COM', 'LL.COM'):
            open(os.path.join(game, name), 'wb').write(loader)
        print('Patched the loader in', game, '- run LL.COM in DOSBox.')
        return
    if os.path.exists(out):
        sys.exit('%s already exists; remove it first.' % out)
    shutil.copytree(game, out)
    for name in ('SIERRA.COM', 'LL.COM'):
        open(os.path.join(out, name), 'wb').write(loader)
    print('Wrote', out, '- run LL.COM (or SIERRA.COM) in DOSBox.')

if __name__ == '__main__':
    main()
