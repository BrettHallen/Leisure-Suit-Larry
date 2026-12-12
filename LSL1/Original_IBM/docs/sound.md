# LSL1 (AGI v2.917) sound: the SOUND format and the player

## TL;DR

* A SOUND resource is four lists of notes, one per voice: three tones and
  a noise. Each note is 5 bytes: how long, the two bytes for the sound
  chip, and the volume.
* On a PCjr or Tandy all four voices go to the SN76496-type sound chip.
  On a PC only the first voice plays, on the speaker.
* The player runs from the 60 Hz timer, so durations are in 60ths of a
  second. Each tone note also starts a short volume envelope.
* The game waits for the flag a sound sets when it ends, so the length of
  a sound is part of the game, and it differs between PC and Tandy.

## The SOUND resource

| Offset | Size | What |
|---|---|---|
| 0 | 2 x 4 | where each voice's notes start (low byte first), voices 0-3 |
| ... | 5 each | the notes |

A note:

| Byte | What |
|---|---|
| 0-1 | duration in ticks of 1/60 s, low byte first. FFFFh ends the voice |
| 2 | chip data byte: the upper 6 bits of the 10-bit divider |
| 3 | chip latch byte: `1 vv 0 dddd`, the voice and the low 4 bits of the divider. For the noise voice (`1110 0 f rr`) it holds the noise mode, and byte 2 isn't sent |
| 4 | attenuation in the low 4 bits: 0 loud, 15 off (the high nibble, the chip's volume latch, isn't used) |

The tone frequency on the chip is 3579545 / (32 x divider) Hz.

## The player (code addresses)

| Where | What |
|---|---|
| 510Bh | sound (start): stops any sound, clears the done flag, then 7ECFh |
| 516Ch | stop.sound |
| 7ECFh | start: voice pointers to DS:177E, durations (DS:1786) all 1, active (DS:178E) and envelope step (DS:1796) all FFFFh. PC (machine type 0 or 8): 1 voice (DS:17FA = 2, DS:17FC = 1); otherwise 4. On the chip machines it sets bits 5-6 of port 61h (the PCjr/Tandy sound enable) |
| 7F55h | each 60 Hz tick (from the int 8 handler at 845Ah) while DS:124E is set |
| 7FFAh | stop: speaker off, or 9Fh BFh DFh FFh to the chip; DS:124E = 0; sets the done flag (DS:1260) |
| 802Ch | a note's frequency out |
| 809Bh | a voice's volume out |
| 8115h | speaker divisor = chip divider x 12 |

Each tick, for each voice that is still active:

1. Count its duration down. If it hasn't run out, just do the volume
   (809Bh) and go on.
2. If it ran out, restart the envelope (step 0), except on the noise voice.
   Read the next note. If it is FFFFh, the voice ends: one voice fewer left,
   attenuation 15, volume out.
3. Otherwise take the duration, the two chip bytes and the attenuation,
   send the frequency (802Ch), then the volume (809Bh).

When no voices are left, or flag 9 (sound on) is off, the player stops
(7FFAh) and sets the done flag.

## Turning sound off and on (F2, Ctrl+S)

* Flag 9 is "sound on". LSL1 maps F2 and Ctrl+S to controller 2, which
  flips it.
* When the flag is off, the next tick (7F55h) stops the player (7FFAh):
  the speaker or chip goes quiet and the sound's done flag is set, as if
  the tune had ended. The game carries on as if it had.
* Turning the flag back on doesn't bring that tune back. Nothing plays
  until the game starts a new sound. On the title screen that is soon,
  because the title logic starts its tune again when the last one ends.
  Elsewhere a tune that was cut off stays off.
* Checked under emulation: Ctrl+S off and on at the title, PC and Tandy,
  with the same writes to the sound hardware in the original and the
  remake.

## Volume (809Bh)

* Attenuation 15 is sent as it is (off).
* While an envelope runs, the next byte from the table at DS:17AE is added
  to the note's attenuation (clamped to 0-15). The result is kept at
  DS:179F. Then the sound volume v23 is added (clamped to 15) and that is
  sent. The table is FEh FDh FEh FFh 00h 00h, then 1 to 0Dh rising slowly,
  ended by 80h: a little louder at first, then fading over about a second.
* When the table ends (80h), the note's attenuation becomes the last
  envelope level, and from then on v23 is no longer added. This is how the
  original behaves.
* On a Tandy (machine type 2), anything louder than 8 is made 2 steps
  quieter.
* The byte goes to the chip as the voice's volume latch (DS:17F2: 90h, B0h,
  D0h, F0h) ORed with the attenuation.
* On a PC (machine type 0, not 8), a voice at attenuation 15 turns the
  speaker off here.

## The PC speaker (802Ch, machine type 0 or 8)

* Attenuation 15 at the start of a note turns the speaker off (port 61h,
  bits 0-1 cleared).
* Otherwise: divider = (latch byte & 0Fh) + (data byte & 3Fh) x 16, the
  timer 2 divisor is divider x 12 (mode B6h to port 43h, then 42h low and
  high), and the speaker goes on (61h bits 0-1 set). That gives
  1193182 / (12 x divider) Hz, about 11% below the chip's pitch.
* There is no volume on the speaker. A note longer than its envelope whose
  attenuation reaches 15 when the envelope ends goes silent.

## Machine type

DS:1126 picks the path: 0 PC and 8 PS/2 use the speaker; 1 PCjr and
2 Tandy use the chip. The switches are `-p` (0), `-t` (2) and `-s` (8).
The machine type also changes the game (v20, v22, keys): see
[interpreter.md](interpreter.md).

## How it was checked

`agisim.py --dump` writes `sound.txt`: every write to ports C0h, 42h, 43h
and 61h with its timer tick. The remake's `test/lockstep.py --sound`
(with `--machine pc` or `--machine tandy`) runs the same keys in the remake
and compares the writes. They match exactly: the title tune, turning sound
off and on with F2, and walking and Tandy volume keys in the street (up to
6,100 writes).

## Found while building the Spectrum Next remake

The Next plays the Tandy version (machine type 2), so these were checked
under emulation with `-t`:

* **Every byte to the chip matches**, tick by tick, in the Next remake's
  `test/lockstep.py --sound`: the title tune (4,078 bytes), the age check
  and quiz (2,050), walking with the number keys and the volume keys
  (7,734), and saving a game (4,655).
* **The volume keys can't go past either end.** Logic 0 makes `-`
  (controller 39) add 1 to v23 only while it is under 15, and `+` or `=`
  (controller 38) take 1 off. AGI's decrement stops at 0, so `+` at the
  loudest (v23 = 0, as the game starts) does nothing.
* **The number keys walk only in the game's own loop.** On a Tandy the
  digits become directions (46E8h) when the cycle reads its events
  (357Ch), so a typed command can't hold a digit. `get.num` and
  `get.string` read their keys themselves, so the age check, the phone
  number and the casino bets still take digits: an age of 30 is accepted
  with `-t` as with `-p`.
* **No LSL1 sound uses the Tandy's "periodic" noise.** The noise voice of
  sounds 10, 11 and 15 has audible white-noise notes (`rr` 0, 1 and 2); every
  other noise note is at attenuation 15.
