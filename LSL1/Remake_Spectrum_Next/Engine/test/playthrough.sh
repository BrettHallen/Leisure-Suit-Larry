#!/bin/sh
# The whole game, start to finish, in lockstep with the original (agisim).
# Part 1: the start to the casino (77 points), ends by saving the game.
# Part 2: restores that save (the Next's own) and plays to the ending (217
# of 222 points) and the game's quit. About 30,000 cycles; takes a few minutes.
#   test/playthrough.sh [Original_IBM folder]   (run from Engine, after build.sh)
set -e
ORIG=${1:-../../Original_IBM}
WORK=build/playthrough
rm -rf "$WORK"
mkdir -p "$WORK/saves1" "$WORK/saves2" "$WORK/seed"
echo "Part 1: start to the casino"
python3 test/lockstep.py --orig "$ORIG" --keys "$(cat test/walkthrough1.keys)" \
    --work "$WORK/part1" --saves "$WORK/saves1"
python3 test/savecmp.py "$WORK/saves1/agisim/lllllsg.1" "$WORK/saves1/next/lllllsg.1"
cp "$WORK/saves1/next/lllllsg.1" "$WORK/seed/lllllsg.1"
echo "Part 2: the casino to the ending (with the sound chip compared too)"
python3 test/lockstep.py --orig "$ORIG" --keys "$(cat test/walkthrough2.keys)" \
    --work "$WORK/part2" --saves "$WORK/saves2" --seed "$WORK/seed/lllllsg.1" --sound
