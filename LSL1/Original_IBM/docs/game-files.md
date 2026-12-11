# Setting up your own game files

## TL;DR

* You need the two 360 KB disks of the 1987 release (interpreter 2.917),
  as disk images (`.img`).
* Copy the files from both disks into `Original_IBM/Game_Files/Game`.
  That's all the remakes and the analysis tools need.
* To run the original itself (in DOSBox, or with `tools/agisim.py`),
  the loader also needs patching with `tools/patch_loader.py`. That needs
  the decryption key from a copy that has already been cracked.
* Git ignores `Game_Files`. Never commit anything from it.

## 1. Get the files off the disks

Any of these works. Put disk 1's files in `Game_Files/Disk1` and disk 2's
in `Game_Files/Disk2`.

* **Our tool** (Python 3.8+, no extras), from `Original_IBM/tools`:

  ```
  python3 extract_disk.py disk1.img ../Game_Files/Disk1
  python3 extract_disk.py disk2.img ../Game_Files/Disk2
  ```

  Without a folder name it just lists the files.
* **mtools**: `mcopy -n -m -i disk1.img ::* ../Game_Files/Disk1/`
  (the same for disk 2).
* **Mount the image**: on a Mac, double-click the `.img` (or
  `hdiutil attach -readonly disk1.img`). On Linux,
  `sudo mount -o loop,ro disk1.img /mnt`. Then copy the files out.

## 2. Make the game folder

Do what the game's own installer (`_INSTALL.BAT`) does:

1. Copy everything from `Disk1` into `Game_Files/Game`.
2. Copy `VOL.*` from `Disk2` into `Game_Files/Game` too. (Disk 2 also has
   `OBJECT` and `VOL.0`, the same as disk 1's.)
3. Copy `SIERRA.COM` to `LL.COM` in the same folder. The installer names
   the loader `LL.COM`, and that's what you start in DOSBox.

The folder then holds `LOGDIR`, `PICDIR`, `VIEWDIR`, `SNDDIR`, `VOL.0`,
`VOL.1`, `VOL.2`, `OBJECT`, `WORDS.TOK`, `AGIDATA.OVL`, `AGI`, the
`*.OVL` drivers and `HGC_FONT`. The desktop remake, the Spectrum Next
converter and the analysis tools read only these files, and they never
change them.

## 3. Only to run the original: the loader

The 1987 loader (`SIERRA.COM`, "LOADER v3.0") checks for the original key
disk. It runs `A:CPC.COM`, which reads the protected disk and writes a
128-byte key to CS:0141. The key decrypts the interpreter (`AGI`). On a
disk image the check fails, and without the key the interpreter can't run.

`tools/patch_loader.py` replaces the check with NOPs and puts the key in.
It takes the key from a loader that has already been cracked. The one
used here came from a later repack of the game, the one on the Internet
Archive, whose `SIERRA.COM` has the key filled in at the same place:

```
cd Original_IBM/tools
python3 patch_loader.py --in-place ../Game_Files/Game PATH/TO/CRACKED/SIERRA.COM
```

It patches `SIERRA.COM` and `LL.COM` in the folder. First it checks that
the key really decrypts your `AGI`, and it leaves an already-patched
loader alone. `Disk1/SIERRA.COM` stays as it was. Without `--in-place`,
it writes a patched copy of the folder to `../Game_Files/Play` instead.

If you have the real key disk, you don't need this: run the game the way
it was meant to run.

## Checking it

* `python3 agi_resources.py` lists every resource: 46 logics, 43
  pictures, 151 views and 28 sounds.
* `python3 agisim.py --selftest` (needs `pip install unicorn` and the
  patched loader) boots the original and reaches the age check.
