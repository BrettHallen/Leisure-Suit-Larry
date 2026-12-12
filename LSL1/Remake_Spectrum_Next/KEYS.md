# Leisure Suit Larry 1 on the Spectrum Next: the keys

**TL;DR:** walk with the cursor keys, type what Larry should do and press
Enter. **Edit** opens the menus, **True Video** shows what Larry carries.
For a PC function key press **Inv Video**, then the digit (Inv Video, 5 is
F5, Inv Video, 0 is F10). Alt is **Symbol Shift** with the letter, and Ctrl
is **Graph**, then the letter.

The Next plays the game as a Tandy 1000 did: the music in three voices and
noise, the number keys walk Larry, and the + and - keys set the volume.

On the Next's own keyboard Edit is Caps Shift + 1, Caps Lock is Caps Shift + 2, True Video is Caps Shift + 3,
Inv Video is Caps Shift + 4, Graph is Caps Shift + 9 and Delete is Caps Shift + 0. The cursor keys are
Caps Shift + 5, 6, 7 and 8, and Break is Caps Shift + Space.

## Walking

| Next | PC | What it does |
|---|---|---|
| Cursor keys (Caps Shift + 5, 6, 7, 8) | arrow keys | Larry walks that way. The same key again stops him. |
| 7, 8, 9, 4, 6, 1, 2, 3 | Tandy number keys | Larry walks that way too, as on a numeric keypad: 8 up, 2 down, 4 left, 6 right, 7 9 1 3 the diagonals. |
| 5 | Tandy 5 | Larry stops. |

The number keys walk only while you play, so a command can't have digits in
it (none needs them). In a box that asks for a number or a name (your age, a
phone number, a bet) they type digits as usual.

## Typing

| Next | PC | What it does |
|---|---|---|
| Letters, digits, Space | the same | type a command ("look", "open door", "get wallet") |
| Caps Shift + a letter | Shift + a letter | a capital letter |
| Symbol Shift + a key | the same symbol | the symbol printed on that key in red (? , - + and so on; Z X V D E I M P are Alt keys) |
| Enter | Enter | do the command; close a message box |
| Delete (Caps Shift + 0) | Backspace | rub out the last letter |
| Inv Video, 3 or Graph, E | F3 or Ctrl-E | type the last command again |
| Graph, C | Ctrl-C | rub out the whole line |

## Game functions

| Next | PC | What it does |
|---|---|---|
| Edit (Caps Shift + 1) or Break (Caps Shift + Space) | Esc | open the menu bar (cursor keys to choose, Enter to pick, Edit to close) |
| True Video (Caps Shift + 3) | Tab | what Larry is carrying |
| Inv Video, 1 | F1 | help |
| Inv Video, 2 | F2 | sound on or off |
| Inv Video, 5 | F5 | save the game |
| Inv Video, 7 | F7 | restore a saved game |
| Inv Video, 9 | F9 | restart the game |
| Inv Video, 0 | F10 | change the speed, a step each press (it goes round) |

In the menus you also find About, the calculator and puzzle jokes, See Object,
Bodily Function, Quit, the clock, the boss key and Pause.

## Sound (the Tandy's keys)

| Next | PC | What it does |
|---|---|---|
| Symbol Shift + J | - | the sounds one step quieter |
| Symbol Shift + K or Symbol Shift + L | + or = | the sounds one step louder |
| Inv Video, 2 | F2 | sound on or off |

The game starts at its loudest; - turns it down, up to 15 steps.

## In the casino

| Next | PC | Blackjack | Slot machine |
|---|---|---|---|
| Inv Video, 4 | F4 | deal (ready to play) | bet less |
| Inv Video, 6 | F6 | another card | bet more |
| Inv Video, 8 | F8 | stand | pull the handle |

## The age quiz

| Next | What it does |
|---|---|
| a, b, c or d | your answer |
| X | the right answer (a cheat the remake adds, as the desktop remake does) |

## The PC's Alt and Ctrl keys

**Symbol Shift + a letter is Alt** for the eight Alt keys the game uses.
Those eight letters give Alt instead of their red symbols (so : # / \ and
the others below aren't typed); every other Symbol Shift key types its
symbol as before, so the volume keys and - for phone numbers still work.

| Next | PC | What it does |
|---|---|---|
| Symbol Shift + Z | Alt-Z | quit (Enter to confirm: the Next starts again, as the PC went back to DOS) |
| Symbol Shift + X | Alt-X | skip the age quiz |
| Symbol Shift + V | Alt-V | which version this is (the credits) |
| Symbol Shift + D | Alt-D | Sierra's debug mode on or off (on shows the credits too) |
| Symbol Shift + E | Alt-E | (debug mode) Larry's details: where he is, his size, priority, step size |
| Symbol Shift + I | Alt-I | (debug mode) the same for any object (it asks for the number) |
| Symbol Shift + M | Alt-M | (debug mode) the memory box (see below) |
| Symbol Shift + P | Alt-P | (debug mode) the priority screen, until Enter or Edit |

On the Spectrum Symbol Shift + M is the full stop and Symbol Shift + P the
double quote. No command in the game needs either.

The credits are the game's two boxes, then one the remake adds:
"Spectrum Next remake Dec 2026 / Claude Opus 5.5".

Alt-M shows the PC's box, but the Next has no heap to report. "heapsize"
is the PC's own figure (57744, on a 640K PC). "now" and "max" are the
bytes of game data loaded now and the most seen when you asked, "rm.0,
etc." is logic 0's size, and "max script" is the real thing, as on the PC.

**Graph (Caps Shift + 9), then a letter, is Ctrl** and that letter, the same
way Inv Video, then a digit, is a function key.

| Next | PC | What it does |
|---|---|---|
| Graph, B | Ctrl-B | the boss key (to get back, restore a game; with none, F9 starts again) |
| Graph, C | Ctrl-C | rub out the whole line |
| Graph, E | Ctrl-E | type the last command again |
| Graph, J | Ctrl-J | the joystick (does nothing on the Next) |
| Graph, R | Ctrl-R | the graphics mode (only for CGA screens: does nothing on the Next) |
| Graph, S | Ctrl-S | sound on or off |

## The trace window (debug mode)

| Next | PC | What it does |
|---|---|---|
| Caps Lock (Caps Shift + 2) | Scroll Lock | (debug mode) open or close Sierra's trace window |
| Enter or any key | any key | (trace window) run the next command |
| Symbol Shift + K | + | (trace window) run on to the next logic call |

The PC's Scroll Lock is the Next's Caps Lock key. It only opens the window
while debug mode (Symbol Shift + D) is on. The box over the picture then
shows each command the game's logic runs, one at a time: the logic's
number, the command and its numbers, a second line with the variables'
values for commands that take variables, and :T or :F for a test's answer.
A line of = marks the start of each game cycle. Sierra's own list of test
names is one out (greatern shows as greaterv, and so on); the PC shows them
that way too. The window doesn't stop sprites drawing over it, just as on
the PC.

## The two versions

| File | Letters |
|---|---|
| `LSL1.NEX` | the IBM PC's font, as the original looks |
| `LSL1N.NEX` | the Next's own letters |


## The viewer

`LSL1VIEW.NEX`, a separate program in the same folder, shows the game's
pictures and views.

| Key | Pictures | Views |
|---|---|---|
| P or cursor right | the next picture | the next view |
| O or cursor left | the picture before | the view before |
| A or cursor down | | the next loop |
| Q or cursor up | | the loop before |
| Space | the visual or the priority screen | stop or start the animation |
| M | | the next cel |
| B | | the background colour |
| V | to the views | to the pictures |
