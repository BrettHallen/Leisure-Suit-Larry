# LSL1 (AGI v2.917) saved game format

## TL;DR

* A saved game is a 31-byte description, then five blocks. Each block is
  a 2-byte length (low byte first) and then that many bytes.
* The blocks are: the data segment from DS:0002, the animated objects,
  the inventory, the "script" of everything loaded and drawn in this room,
  and the table of loaded logics.
* Restoring reads the blocks back, then replays the script to rebuild the
  screen.
* The save routine is at AGI 2753h. The save and restore screens are AGI
  851Eh to 8BC6h. The desktop remake (`Remake_SDL3/src/core/save.c`)
  writes files the original can read, and reads the original's files.

## File names and folders

* Files are called `<id>sg.N` (AGI 5AABh), where `<id>` is the game id
  (DS:0002, set by set.game.id) and N is the slot, 1 to 12. LSL1 sets
  the id to `LLLLL`, so its saves are `LLLLLSG.1` to `LLLLLSG.12`.
* The game asks for a directory the first time. It keeps the answer at
  DS:1958 and the description at DS:1C62.
* While the save and restore screens are up, the escape character
  (DS:0D0D) is `@` instead of `\`, so that paths with backslashes show.
* The interpreter finds old saves with int 21h 4Eh (find first) and reads
  their dates with 57h.

## Layout

| Part | Size | What |
|---|---|---|
| Description | 31 bytes | what the player typed, zero-padded |
| Block 1 | 2 + 05E1h | DS:0002 to 05E2: game id, variables, flags, clock, horizon, block, key map, strings, text settings and more |
| Block 2 | 2 + n*2Bh | the animated object table (from the word at DS:0963), 2Bh bytes each |
| Block 3 | 2 + n | the OBJECT file after its 3-byte header, decrypted, with each item's room |
| Block 4 | 2 + n | the script buffer (DS:16FD): every load, draw and discard since the room began, 2 bytes each (type, number) |
| Block 5 | 2 + n | the logic table (DS:097D), 4 bytes per loaded logic (number, where it starts running), ended by FFFFh |

Script entry types (AGI 50A4h and friends): 0 load logic, 1 load view,
2 load picture, 3 load sound, 4 draw picture, 5 add.to.pic (the next three
entries hold view, loop, cel, x, y and priority), 6 discard picture, 7 discard view, 8 overlay picture.

## Things that are easy to get wrong

* The logic table starts with a dummy entry {0, 0}. The real walk starts at
  DS:096F.
* Block 1 holds pointers too. They are only valid in the interpreter that
  wrote them, and restoring doesn't use them, so two saves of the same
  moment can differ there. v8 (free memory) differs as well.
* The trace logic (logic 53 in LSL1) is loaded after every new.room and
  restart (AGI 182Bh) without being recorded in the script.
* Restoring (AGI 6755h) stops the sound, forgets every object, replays the
  script with recording turned off, and then sets up each animated object
  again. Flags are put back only for objects that are animated.
* The text colour has a stack of five (DS:174F, count DS:176D,
  push 78C2h, pop 78FCh). The save screens push and pop it.

## How it was checked

`agisim.py --save-dir DIR` lets the real interpreter write saves into a
folder. The remake's `test/savecmp.py` compares a save from the remake with
one from the original at the same moment: no differences apart from v8 and
pointers. `test/lockstep.py --saves DIR` then restores each file in both
and checks they run the same, cycle by cycle, both ways round.

## Found while building the Spectrum Next remake

* The script starts switched off (DS:1703 = 0) with a size of 50
  (DS:0141). Its buffer is made by the first new.room (or script.size)
  after a size is set, and only once. LSL1's logic 0 sets script.size(144).
  Adding to a full script is error 11.
* An add.to.pic takes four entries: (5, 0), then (view, loop), (cel, x),
  (y, priority), each pair in that order.
* An object's blit pointer (+14h in block 2) can stay set after the object
  is erased: the PC doesn't clear it. The remakes keep it 0 when the object
  isn't drawn. Restoring doesn't use it, so saves still go both ways.
* The Next's check also covered the screens' other paths: "There are no
  games to restore", "There is no directory named", Esc, and picking a game
  with the arrow keys (they wrap round). They match the real interpreter.
