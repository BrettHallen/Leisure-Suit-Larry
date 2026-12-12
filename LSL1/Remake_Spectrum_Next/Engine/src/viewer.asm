; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; viewer.asm: LSL1VIEW.NEX, the viewer of the game's pictures and views
; (steps 1 and 2), as a program of its own (Brett, 2026-12-12). It is
; main.asm with the viewer in: it goes straight to the viewer instead of
; the game. LSL1.NEX leaves the viewer out.
;
;   zxbasm --zxnext src/viewer.asm -o build/viewer.bin -M build/viewer.map

#define VIEWER
#include "main.asm"
