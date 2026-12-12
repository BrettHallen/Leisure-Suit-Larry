# LSL1 gameplay logic: how the game works

A first pass, built from the decompiled scripts (`tools/agi_logic.py`) and
the cross-reference report (`tools/agi_xref.py`). Room names are our own
labels. Points and numbers were read from the bytecode; the story notes are
a summary in our own words. Anything marked *(to check)* is a reading we have
not yet confirmed by playing.

## TL;DR

* 46 logic scripts. Logic 0 runs every cycle and does all the shared work.
  Each room has its own logic with the same number as the room and its
  background picture.
* The player starts at 10 PM outside Lefty's with $94 and has until dawn.
  Running out of money or time ends the game.
* Four areas, joined by taxi: Lefty's bar, the convenience store, the disco,
  and the casino with its hotel. A wedding chapel sits beside the casino.
* Top score is 222. The script sets it in logic 51, and adding up every
  score increase in all the logics gives exactly 222, which is a good check
  that the decompiler reads everything.
* The parser knows 1086 words in 336 synonym groups. Scripts contain 734
  `said()` tests. "look" is by far the most common verb.
* 160 flags and 117 variables are used. The key ones are listed below.

## How a game cycle runs

The AGI interpreter runs logic 0 once per cycle (about 20 a second at normal
speed). In LSL1, logic 0 does this, in order:

1. Error handler (logic 54) if the interpreter reported an error.
2. First run only: build the menu bar, call logic 51 (one-time setup of
   all globals), then go to room 1 (title).
3. On entering a new room: logic 50 resets per-room state, then the room's
   own logic runs its set-up part.
4. Global keys and menu items: sound, speed, help (logic 55), the "boss
   key" screen (room 20), save, restore, restart, quit, inventory.
5. Once a second: advance the in-game clock, count down timers (breath,
   timed messages, the "bodily function" pause).
6. Call the current room's logic (`call.v(room_no)`).
7. Shared replies: "you're not close enough", "you already have it",
   "you don't have it", "Ok". Room logics just set a flag (f54, f55, f68,
   f67) and logic 0 prints the message.
8. Game-over checks (out of money, dead), then fallback replies to common
   phrases the room did not handle (greetings, look at money, use items
   that work anywhere).
9. Room changes: if a room set v76, logic 0 switches to that room and
   remembers which edge Larry left by (v78), so the next room can place him.

This "flag in the room, message in logic 0" pattern keeps the room scripts
small. The remake can copy it directly.

## Logic map

| Logic | What it is |
|------:|------------|
| 0 | main loop, global parser replies, menus, clock, money, deaths |
| 1 | Sierra and title screens |
| 2, 3, 4 | three banks of adult trivia questions (one picked at random) |
| 6 | age check and quiz |
| 8 | death sequence (the "Sierra rescue team" joke) |
| 9 | dark alley trap that kills Larry if he wanders off the street *(to check)* |
| 10 | inside the taxi; choose a destination |
| 11 | street outside Lefty's |
| 12 | alley behind Lefty's |
| 13 | Lefty's restroom |
| 14 | hallway at the back of Lefty's |
| 15 | Lefty's bar |
| 16 | back room with the guard at the stairs |
| 17 | upstairs bedroom |
| 19 | dawn ending (time ran out) |
| 20 | "boss key" fake screen |
| 21 | inside the convenience store |
| 22 | outside the convenience store |
| 23 | outside the disco |
| 24, 25 | inside the disco |
| 31 | casino floor |
| 32 | outside the casino |
| 33 | outside the wedding chapel |
| 34 | inside the wedding chapel |
| 35 | casino lobby and glass elevator |
| 36 | cabaret lounge show |
| 37 | slot machine (with logic 58 for payouts) |
| 38 | blackjack table (with logic 56 for the card display) |
| 40 | hotel corridor |
| 41 | honeymoon suite |
| 42 | penthouse entrance and guard |
| 43 | rooftop garden and spa |
| 44 | penthouse living room |
| 45 | penthouse bedroom |
| 50 | per-room reset, run on every room change |
| 51 | one-time set-up of globals (money, clock, max score) |
| 52, 53 | debug mode: teleport, show variables, command names for tracing (see [debug-mode.md](debug-mode.md)) |
| 54 | interpreter error reporter |
| 55 | help screen |
| 57 | street helper shared by all outdoor rooms: traffic deaths and hailing a taxi |

Exits between rooms come from `agi_xref.py` (see "exits (v76)").
The street rooms (11, 22, 23, 32, 33) lead to the taxi (room 10). The taxi
can drive to Lefty's (11), the store (22), the disco (23), the casino (32)
and the chapel (33).

## Opening: the age check

Room 6 asks the player's age. Under 18 or over 99 quits the game. Then it
picks one of the three question banks at random (logic 2, 3 or 4), and asks
five multiple-choice questions. Fail and you get one more try with a new set;
fail again and the game quits. The questions are a period joke "adults only"
check, not real copy protection. A restarted game skips the quiz (f30).

## Global systems

| What | Where | Notes |
|------|-------|-------|
| Money | v90 | starts at 94. Hitting 0 is game over. The casino caps winnings at $250. Shown with "look money". |
| Clock | v119 hour, v116 minute, v115 second | starts at 10 (PM). Ticks once a second of real play, except in the title (1), quiz (6) and dawn ending (19). Outdoor rooms check for hour 5-9 and send Larry to the dawn ending (room 19). |
| Bad breath | v72, v71, f66 | a 10-minute countdown. When it runs out, women in the game react to his breath until he uses the breath spray. |
| Player state | v30 | 0 is normal; other values mark special poses and scenes. 1 means dead: only restore or restart work. |
| Room switch | v76, v78 | v76 = room to enter; v78 = edge he left by. |
| Score | v3, max v7 | 222 in total. |
| Debug mode | f32 | turns on logics 52 and 53 and allows the trace window (f10). See [debug-mode.md](debug-mode.md). |

Flags set by room scripts for logic 0 to answer:

| Flag | Meaning |
|------|---------|
| f54 | not close enough |
| f55 | already have it |
| f67 | print "Ok." |
| f68 | don't have it |
| f69 | a woman is close enough to notice bad breath or smells |

## Inventory

21 entries in OBJECT (item 0 is a placeholder). Larry starts with four
things in his pocket (wallet, breath spray, pocket lint, wrist watch). The
rest start in rooms:

| Item | Starts in room |
|------|---------------:|
| Apple | 32 |
| Diamond Ring | 13 |
| Glass of Whiskey | 15 |
| Remote Control, Rose | 14 |
| Prophylactic, Bottle of Wine, "Jugs" Magazine | 21 (bought) |
| Box of Candy | 17 |
| Inflatable Doll | 45 |
| Disco Pass | 35 |
| Pocket Knife | 22 |
| Hammer, Bottle of Pills | 12 |
| Rope | 41 |
| Used Prophylactic | nowhere until used |

The xref report lists, per logic, which items it gives, takes and tests for.

## Score by room

Adding up every score increase in each logic:

| Room | Points | | Room | Points |
|-----:|-------:|-|-----:|-------:|
| 0 (global) | 2 | | 24 | 6 |
| 10 | 1 | | 25 | 24 |
| 12 | 11 | | 32 | 3 |
| 13 | 6 | | 33 | 1 |
| 14 | 3 | | 34 | 12 |
| 15 | 1 | | 35 | 1 |
| 16 | 11 | | 36 | 1 |
| 17 | 23 | | 41 | 14 |
| 21 | 6 | | 42 | 10 |
| 22 | 23 | | 43 | 15 |
| 23 | 5 | | 45 | 43 |

Total 222. Most awards are guarded by a "done it once" flag, so each can only
be earned once.

## Overall flow

In broad strokes: Larry needs money, gifts and a few key items to win over
three women in turn, each scene leading on to the next area. The bar gives
access to the first encounter. The store sells the supplies. The disco is
where he meets the woman he takes to the chapel. The honeymoon goes wrong,
which leads up through the hotel to the penthouse and the final scene on the
roof. Gambling in the casino is the main way to top up money. Dawn and
running out of money are the two hard deadlines. The per-room tables above
plus the decompiled scripts give the full puzzle chain; a step-by-step
dependency chart is the natural next document.

## Parser vocabulary

The most-used word groups in `said()` tests are, in order: rest-of-line,
look, the women (one group covers all their names), give/put, get/take,
push/pull, the male characters, use, and talk. The `rol` group (rest of
line) is used a lot because the scripts often only care about the first
word or two.

## Remake notes

* Logic 0's ordering matters. Rooms run *after* the global keys and clock,
  and the shared replies run *after* the room. Keep that order.
* Variables are bytes and wrap at 256. The card games and clock rely on
  that range, so keep them as `uint8_t` in C.
* All text the player sees lives in the logic message blocks. A remake can
  read it from the owner's files at run time, like the graphics.
