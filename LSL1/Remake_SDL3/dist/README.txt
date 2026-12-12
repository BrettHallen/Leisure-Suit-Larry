Leisure Suit Larry in the Land of the Lounge Lizards (1987): desktop remake
===========================================================================

TL;DR: start the program, pick the folder with your own copy of the
original game, and play.

You need your own copy
----------------------
The remake plays the original game's own files. Point it at the folder
that holds them: LOGDIR, PICDIR, VIEWDIR, SNDDIR, VOL.0, VOL.1, VOL.2,
OBJECT, WORDS.TOK and AGIDATA.OVL. It remembers the folder. It reads the
files and never changes them.

Starting it
-----------
* macOS: open "Leisure Suit Larry.app". The first time, macOS may say it
  can't check the app. Right-click (or Control-click) it, choose Open, then
  Open again.
* Windows: run lsl1.exe. If Windows SmartScreen warns you, choose
  "More info", then "Run anyway".
* Linux: run ./lsl1.

Keys
----
The game's own keys work as on a PC: arrows walk, type commands and press
Enter, F1-F10 and Alt+letter do what the game says. The remake adds:

  Alt+Enter   full screen
  F11         square pixels on or off
  Alt+G       next display: EGA, CGA RGB, CGA composite, Hercules
  Alt+S       computer: IBM PC (PC speaker) or Tandy 1000 (3-voice sound)
  Alt+T       same as Scroll Lock (the debug trace window), for a Mac

(On a Mac, Alt is the Option key.)

In the age quiz, X counts as the right answer.

Letters: the original used the PC's own ROM font. The IBM EGA one comes
with the remake (ibm-ega__8x8.bin). To use another 8x8 ROM font (2048
bytes), put it in the game folder, or name it in settings.txt (font=...).

Saved games
-----------
They are in the original's format, in a "saves" folder next to
settings.txt (your user folder: Application Support on a Mac, AppData on
Windows, ~/.local/share on Linux).
