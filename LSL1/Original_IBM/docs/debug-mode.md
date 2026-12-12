# Sierra's debug mode in LSL1

## TL;DR

* Alt-D turns it on and off (logic 0, controller c15, flag f32). Turning it
  on shows the game's credits and the interpreter's version box.
* It is Sierra's testing kit, left in the shipped game. Nothing in the story
  changes. It adds keys and typed commands (all in logic 52) to inspect
  objects, memory and the priority screen, jump to any room, move Larry,
  take any item and read or change any variable or flag.
* It also allows the interpreter's **trace window** (flag f10): Scroll Lock
  opens it and the game then stops before every logic command and shows it.
* It costs memory: logics 52 and 53 are loaded again in every room, and at
  the blackjack table that is too much (see the end).

## How it is wired

| Where | What |
|---|---|
| Logic 51 (start-up) | `set.key(0, 32, c15)` Alt-D, `set.key(0, 18, c16)` Alt-E, `(0, 23, c19)` Alt-I, `(0, 50, c18)` Alt-M, `(0, 25, c20)` Alt-P (the numbers are scan codes). `trace.info(53, 2, 9)`: the trace window takes its command names from logic 53, starts at text row 2 and is 9 rows high. |
| Logic 0, c15 | Toggles f32. Off: resets f10 (trace allowed). On: loads logics 52 and 53, sets f10, prints the credits box (Ver 1.00 6/1/87), calls `version()`, then `accept.input()`, `normal.motion(ego)` and resets f85 (gives control back). |
| Logic 0, every new room | If f32: `load.logics(52)`, `load.logics(53)`, `set(f10)` again. |
| Logic 0, every cycle | If f32: `call(52)`, after the room's logic. Also called while Larry is dead, so the commands work on the death screens. |
| Logic 0, quit | Typing `quit` (or Alt-Z) with f32 set does `quit(1)`: straight back to DOS, no "Press ENTER to quit" question. |

Logic 52 runs only through that `call(52)`, so none of its keys or words do
anything while debug mode is off (the parser then answers as usual).

## Keys

| Key | Controller | What it does |
|---|---|---|
| Alt-D | c15 | debug mode on/off (logic 0) |
| Alt-E | c16 | `obj.status.v(0)`: a box with Larry's (object 0) number, x, y, x size, y size, priority and step size (format at DS:1709). Typing `find` (or locate, search, where) does the same. |
| Alt-I | c19 | asks "Object number:" (`get.num`, numbers over 15 become 15), then the same box for that animated object. |
| Alt-M | c18 | `show.mem`: heapsize, now, max, "rm.0, etc." and max script (see interpreter.md, "the debug commands"). |
| Alt-P | c20 | `show.pri.screen`: the priority screen until Enter or Esc. Typing `look priority` does the same. |
| (none) | c35, c36, c37 | Logic 52 also tests these, but logic 51 never maps a key to them: only their typed words work. |

## Typed commands

Words in the same synonym group work too (see vocabulary-list.md): for
example `show` = `look` = `examine`, `set` = `put` = `give`, `get` =
`take`, `room` = `area`, `object` = `item` = `all`. A command that asks for
numbers uses `get.num` boxes, one per number.

| Type | Asks | What it does |
|---|---|---|
| `tp` | New room | `new.room.v`: jump to that room. Jumping to rooms 2-4 (the quiz banks) stops with "Sound(2) not loaded" in the original too. |
| `position` | X, then Y | `reposition.to.v(ego, x, y)`: moves Larry there, taking the nearest free spot. |
| `sp`, `xy`, `show position`, `room number`, `room` | | Toggles f33. While f33 is set, the bottom row shows Larry's position (`x/y` at column 16) every cycle, and "Room N" (column 26) when a room starts. Rooms 37 and 38 (slots, blackjack) reset f33 because they use that row. |
| `object number` (`all number`) | | A text screen listing items 1-20 with their names ("Number  Name of Object"), until a key. |
| `object room` (`all area`) | Object number | Prints "Object N is in room R." (room 255 = Larry has it). |
| `gimme gimme` | | Puts items 1-20 in room 255, so Larry has everything. Shows "You gottum, Larry." on the top row. |
| `get all` (`take object`) | Object number | `get.v`: Larry gets that one item. |
| `show flag` | Flag number | Prints "Flag N set" or "Flag N not set". |
| `set flag` | Flag number | Sets it. |
| `reset flag` | Flag number | Resets it. |
| `show var` | Variable number | Prints "Variable N = V". |
| `set var` | Variable number, new value | Sets it. For example v90 is Larry's money. |
| `set priority` | New priority | `set.priority.v(ego, n)`: fixes Larry's priority. |
| `release priority` (`let go priority`) | | `release.priority(ego)`: back to priority from his y. |

## On screen

* "Room N" and Larry's x/y on the bottom row while f33 is set (above).
* An **"H"** at row 24, column 35 while f48 is set. Logic 0 holds room
  changes then: while f48 is set it zeroes v76 instead of doing
  `new.room.v(v76)`. Scenes set it (the blackjack table until you stand up,
  Fawn's dance, the hooker, and so on).
* None of these bottom-row marks are drawn on Hercules (monitor type 2).
* Logic 52 also has messages nothing uses: "%v8 memory pages left." and
  "Unknown word:  \"" (left over from an older interpreter).

## The trace window

The interpreter keeps a trace window for testers, separate from the logics:

* **Opening it.** The keyboard poll (59C1h) reads the shift state (int 16h,
  AH=2). Each time Scroll Lock changes state it opens the window (8BE7h) or
  closes it (8CB2h). It opens only while f10 is set, which debug mode does.
  The `trace.on` command (action 95h, 8BCAh) opens it from a logic the same
  way. LSL1 never uses it.
* **Where.** `trace.info(53, 2, 9)` (action 96h, 8C76h) sets the names logic
  (DS:1D08), the top row (DS:1CFE) and the height (DS:1D00, at least 2). The
  box runs from column 2 to 37.
* **What it shows.** Before each command runs (02DAh for actions, 07FBh for
  tests) it writes one entry, then waits for a key:
  * `logic: name(args)`. The name is message (number) of logic 53 for an
    action, and message 220 + (number) for a test. If the names logic isn't
    loaded it shows `logic: number`. Command 0 shows as `return`.
  * If the command has variable arguments, a second line under the
    brackets gives their values (the other arguments repeat as they are).
  * A test ends with `:T` or `:F`, its result before any `!`.
  * A line of `=` marks the start of logic 0, so each cycle starts with one.
* **Keys while tracing.** Any key runs one command. `+` stops tracing until
  the next logic is called (DS:1D06 = 2, back to 1 at 12E6h), so it skips
  the rest of the logic. Scroll Lock closes the window.
* **A bug in LSL1's names.** Logic 53's test names start at message 220
  with "equaln", but the interpreter looks up 220 + the test number, and
  tests start at 1. So every test shows the next test's name: `greatern`
  shows as "greaterv", `isset` as "isset.v". Action names are right.

Checked in agisim with Scroll Lock pressed by hand and 8E2Bh (the window's
key wait) added as a wait point. Larry in room 11, the first entries:

```
==========================
0: greaterv(17,0)
           (0,0)                  :F
0: isset.v(12)                    :F
0: greaterv(0,0)
           (11,0)                 :T
```

The first is really `greatern(v17, 0)`, "error_code > 0". The second is
`isset(f12)`, "game restored". The third is room_no > 0, true in room 11
(logic 0 tests `!(room_no > 0)`).

More details, found while porting it to the desktop remake (AGI
8D44h..8FADh):

* Each entry first scrolls the box up a row (int 10h ah=6, filled white),
  so the newest entry is always on the bottom row. The text is black on
  white; the box is white with a red frame (colours 040Fh, like a message
  box). Its first text row is the picture's top row + trace.info's row
  + 1 (text row 4 in LSL1), it has trace.info's height, and the text
  goes in columns 2-37. Its bottom edge is worked out from the text row
  times 8 without taking off the picture's top row, so it sits a little
  higher round its text than a message box does.
* The logic number in front is the logic that is running. The variable
  line puts each variable's value where it is a variable (bits from 80h
  down, from the command table) and the plain number where it isn't.
* A test's ` :T` / ` :F` goes at columns 35-37 of the bottom row. Tests
  are shown after they run, actions before.
* `+` sets DS:1D06 to 2, and the next logic call (any logic, 12E6h) sets
  it back to 1. Logic 0 being called sets DS:1D16, which draws the
  `=` line before the next entry.
* A slip in the key wait (8E24h): if Scroll Lock closes the box while it
  waits, the loop ends without reading a key, but it still checks the
  last event it read for '+'. That event slot may have been filled with a
  new '+' since. Then tracing goes on with no box (DS:1D06 = 2, back to
  1 at the next logic) and the game waits for a key at every command. It
  needs '+' typed fast just before Scroll Lock. The desktop remake does
  the same.
* agisim.py can press it: `{scroll}` in a key script (the BIOS keeps it
  as a toggle, int 16h ah=2 bit 10h), and 8E2Bh is one of its wait
  points.

The desktop remake has the trace window too: Scroll Lock, or Alt+T on a
keyboard without one. Its entries match the original's under agisim, and
on Hercules the box matches dot for dot. One difference: on a PC the box
is drawn once, so the game drawing over that part of the screen (Larry
walking past, a new picture) covers it until the next entry. The remake
always keeps it on top.

The Spectrum Next remake has it too, on the Next's Caps Lock key (Caps
Shift + 2), with Symbol Shift + K for `+`. It keeps the PC's ways: the
game's drawing can cover the box until the next entry, and the key-wait
slip above is copied. Checked in lockstep with agisim (`{scroll}`): 158
cycles with the window open and Enter and `+` typed in it, the game's
state the same every cycle. The box and its text match DOSBox's EGA
screen pixel for pixel.

## The memory cost

While f32 is set, logic 0 loads logics 52 (867 bytes) and 53 (2456 bytes)
again after every `new.room`, on top of the room's own resources. The heap
is the rest of the data segment (57744 bytes, however much memory the PC
has). At the blackjack table (room 38) the first deal then stops with "No
memory. Want 1476, have 1326" (seen in agisim), and Enter goes back to DOS.
With debug mode off the table deals fine. Turning debug mode off doesn't
unload them; the next room change does.

The Spectrum Next remake keeps the whole game in memory, so it has no such
limit.
