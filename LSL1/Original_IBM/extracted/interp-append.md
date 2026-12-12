
## Found while building the desktop remake

* **Speed 0.** The cycle wait (7EB1h) waits at least one 60 Hz tick per
  cycle, so even at speed 0 the game runs at most 60 cycles a second and
  keys still come in.
* **Machine type** (DS:1126) changes more than sound. Switches: `-p` gives
  0 (PC), `-t` 2 (Tandy), `-s` 8 (PS/2). v20 is the computer type and v22
  the sound type (1 on a PC, 3 otherwise). On a Tandy the number keys move
  ego too (46E8h, table DS:16CD). The CGA colour mapping of text and views
  (77AAh, 5857h) only happens on machine 0.
* **Sound timing** (7ECFh start, 7F55h tick from the 60 Hz timer, 7FFAh
  stop, 809Bh voice out). The game waits on the flag a sound sets when it
  ends, so the end time matters. On machine 0 and 8 only voice 0 plays and
  counts. More in a sound section once the player is done.
* **add.to.pic** (2D52h) builds the cel in an object record of its own
  (DS:0EAC), cleared first, so its number is 0. It is placed like a
  normal object (fix position) before it is drawn into the picture.
* **Sprites over control lines** keep the control (priority 0-2) nibble of
  the picture.
* **new.room** (1792h) stops the sound, forgets objects, flushes keys,
  resets the script and forgets every logic but logic 0. Then the trace
  logic is loaded without being recorded (182Bh).
* **show.obj** (5E13h) turns script recording off while it shows the view.
* Saved games: see [save-format.md](save-format.md). Text, boxes and input
  on each display: see [game-screen.md](game-screen.md).

### agisim.py additions

* `--args -h` runs the Hercules driver (agisim flips port 3BAh bit 7 so the
  driver's card check passes).
* `--dump` also writes `vram.bin` (the screen: 32 KB from segment [DS:1367]
  on Hercules, else 16 KB at B800h) and `hercbuf.bin`. The final record says
  whether the game was waiting for a key.
* `--save-dir DIR` is where the game's saves go (drive C:, directory
  \SIERRA). int 21h 4Eh and 57h are handled.
* The menu and inventory event wait (453Eh) counts as a key wait, like
  4620h, 45DCh and 1D71h.
