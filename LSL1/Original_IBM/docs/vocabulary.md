# LSL1 parser vocabulary

## TL;DR

* The game understands 1086 words, grouped into 336 groups of synonyms.
  The scripts never see the words, only the group numbers.
* 125 entries are phrases of two or more words, such as phrasal verbs.
  The parser always matches the longest entry it can.
* Three groups are special: 0 (filler words that are thrown away),
  1 (matches any word) and 9999 (matches the rest of the line).
* This doc explains how it works. The full list of every group and its
  words is in [vocabulary-list.md](vocabulary-list.md), made by
  `python3 agi_words.py --md` in `tools/`.

## How a typed line becomes a match

1. The interpreter lowercases the line and strips punctuation.
2. It looks up each word, or phrase, in WORDS.TOK (format in
   [file-formats.md](file-formats.md)). It tries the longest match first, so
   a two-word phrase wins over its first word alone.
3. Words in group 0 are dropped. They are mostly articles and adjectives, so
   "look at the big door" and "look door" end up the same.
4. If a word is not in the dictionary at all, parsing stops. The word's
   position in the line goes into variable 9. Logic 0 uses that number to
   pick its "I don't know that word" reply.
5. What's left is a short list of group numbers. Each `said()` test in the
   scripts compares that list with its own. Group 1 matches any single word
   and group 9999 matches everything after it.
6. The first `said()` test that matches sets the "input parsed" flag (f4).
   Later tests in the same cycle don't match, so the order of tests matters.
   Logic 0's fallback replies only run if no room has claimed the line.

## How the groups are organised

Group numbers are just IDs; they aren't sorted by meaning. Roughly:

| Kind | Examples of what a group holds | Notes |
|------|--------------------------------|-------|
| Filler (group 0) | articles, adjectives, pronouns | 98 words, the largest group |
| Verbs | look, take, give, use, talk, buy, open | groups hold many synonyms; "look" has 10 |
| Nouns for people | one group for the women, one for the male characters | lets one test cover every character |
| Nouns for things | items, furniture, money, doors | usually a few spellings and plurals each |
| System words | save, restore, restart, pause | handled in logic 0 |

About a third of the groups (126) contain a single word.

## Most-used groups in the scripts

Counted over all 734 `said()` tests (see `agi_xref.py`):

1. rest of line (9999)
2. look and its synonyms
3. the women
4. give, put
5. take, get
6. push, pull
7. the male characters
8. use
9. talk, ask

"Rest of line" comes first because many tests only care about the first
word or two, for example "look" followed by anything.

## Remake notes

* Keep the group numbers. The scripts depend on them, not on the words.
* Keep longest-match and the "first `said()` wins" rule. Several puzzles
  rely on a room's test running before logic 0's general reply.
* The remake should still read WORDS.TOK from the owner's copy at start-up,
  the same way it loads the graphics and sounds.
