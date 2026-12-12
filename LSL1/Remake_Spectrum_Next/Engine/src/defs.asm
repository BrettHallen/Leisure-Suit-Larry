; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; defs.asm: the memory map, the ports, the screen's layout.

; ------------------------------------------------------------------ memory (8K pages)
;
; Slots (the Z80's 8K windows):
;   0-3 0000h  BUF: the AGI screen buffer (pages 28-31), 160x168, a byte a
;              pixel: the visual colour in bits 0-3, the priority in 4-7, as
;              the PC keeps it. While a file is read, the 48K BASIC ROM and
;              bank 5 instead (esxDOS needs them)
;   4-6 8000h  the program (pages 4, 5, 0), the vectors at DF00h, the stack below
;   7   E000h  WINDOW: Layer 2, a file as it loads, a resource being read
;
; Pages (an unexpanded Next has 0-95):
;   0, 4, 5    the program            10-11, 14-15  banks 5 and 7 (left alone)
;   16         INDEX.BIN              18-27         Layer 2 (320x256, bank 9)
;   28-31      the AGI screen buffer  34-89         RES.BIN: the whole game (56 pages)
;   32         the flood fill's seeds 33            objects' saved backgrounds
;   1-3, 6-9, 12-13, 17, 90-95: free

BUF         EQU $0000
BUF_W       EQU 160
BUF_H       EQU 168
BUF_SIZE    EQU BUF_W * BUF_H       ; 26880 (6900h)
DATA        EQU BUF + BUF_SIZE      ; the interpreter's variables (6900h-7FFFh, data.asm)
DATA_END    EQU $8000
FILL_PAGE   EQU 32                  ; the flood fill's seeds (x, y), a page at WINDOW
FILL_STACK  EQU WINDOW
FILL_END_H  EQU 0                   ; (the seeds end at 10000h)
WINDOW      EQU $E000
STACK_TOP   EQU $DF00

IDX_PAGE    EQU 16
L2_BANK     EQU 9
L2_PAGE     EQU L2_BANK * 2
BUF_PAGE    EQU 28
RES_PAGE    EQU 34
RES_MAX     EQU 58              ; pages 34-91

; INDEX.BIN (../../Converter/FORMAT.md)
IX_PAGES    EQU 8               ; RES.BIN's pages
IX_SUM      EQU 10              ; the sum of its bytes (word)
IX_COUNTS   EQU 16              ; logics, pictures, views, sounds, files (words)
IX_TABLES   EQU $100           ; 5 tables of 256 entries: page (FFh none), offset, length
IX_ENTRY    EQU 5
IX_TYPES    EQU 5
T_PICTURE   EQU 1
T_VIEW      EQU 2
T_FILE      EQU 4
F_PENS      EQU 2               ; file 2: the pen shapes (128 bytes)
F_FONT      EQU 3               ; file 3: the IBM font's letters 0-127 (1024 bytes; may be empty)
F_AGIDATA   EQU 4               ; file 4: AGIDATA.OVL (8K, a page of its own)

; ------------------------------------------------------------------ the Next

REG_SELECT  EQU $243B
CTC0        EQU $183B           ; the CTC's channels 0 and 1 (the sound's timer)
CTC1        EQU $193B
LAYER2_PORT EQU $123B
F_OPEN      EQU $9A
F_CLOSE     EQU $9B
F_READ      EQU $9D

; ------------------------------------------------------------------ the screen (Layer 2, 320x256)
;
; The PC's screen is 320x200 (EGA): 25 lines of 8x8 letters, the status line
; on the first, the picture (160x168, each pixel two wide) on lines 1-21,
; the input line below. It sits in the middle of Layer 2's 256 rows.

AGI_TOP     EQU 28              ; Layer 2's row for the PC's row 0
PIC_TOP     EQU AGI_TOP + 8     ; the picture's first row

; the EGA colours (the PC's 16, as the AGI pictures and views number them)
C_BLACK     EQU 0
C_BLUE      EQU 1
C_RED       EQU 4
C_GREY      EQU 7
C_YELLOW    EQU 14
C_WHITE     EQU 15

; ------------------------------------------------------------------ the viewer's keys (read_keys)

K_RIGHT     EQU $01             ; P, cursor right
K_LEFT      EQU $02             ; O, cursor left
K_SPACE     EQU $04
K_UP        EQU $08             ; Q, cursor up
K_DOWN      EQU $10             ; A, cursor down
K_V         EQU $20
K_M         EQU $40
K_BACK      EQU $80             ; B
ANIM_FRAMES EQU 5               ; the views' cels: one every 5 frames (10 a second at 50 Hz)
