; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; data.asm: where the interpreter keeps the game's state, in the 5.75K
; after the screen buffer (6900h-7FFFh, slot 3). The names follow
; Remake_SDL3's agi.h, which names where the PC keeps each (DS:xxxx).

G_VARS      EQU $6900           ; v0-v255 (DS:0009): a page of its own, so H = 69h, L = n
G_FLAGS     EQU $6A00           ; f0-f255 (DS:0109), a byte each (0 or 1)
G_OBJS      EQU $6B00           ; the animated objects (DS:0963), OBJ_SIZE bytes each
MAX_OBJS    EQU 20             ; (LSL1 has 17)
G_STRINGS   EQU G_OBJS + MAX_OBJS * OBJ_SIZE        ; s0-s23, 40 bytes each
G_ITEMS     EQU G_STRINGS + 24 * 40                 ; each inventory item's room (FFh: carried)
G_EVENTS    EQU G_ITEMS + 256                       ; the event queue (DS:11B2): 20 of type, value (word), spare
G_CTRL      EQU G_EVENTS + 20 * 4                   ; the 50 controllers (DS:1210)
G_KEYMAP    EQU G_CTRL + 50                         ; set.key (DS:0145): 39 of key (word), controller (word)
G_LOGICS    EQU G_KEYMAP + 39 * 4                   ; the logics loaded, in the order they were (LG_SIZE each)
MAX_LOGICS  EQU 16
G_WORDS     EQU G_LOGICS + MAX_LOGICS * LG_SIZE     ; the words of the last line typed (DS:0C73)
G_VIEW_IN   EQU G_WORDS + 20                        ; views loaded: a bit each (32 bytes)
G_PIC_IN    EQU G_VIEW_IN + 32                      ; pictures loaded
G_SND_IN    EQU G_PIC_IN + 32                       ; sounds loaded
G_UPD       EQU G_SND_IN + 32                       ; the two lists of drawn objects (objs.asm)
G_STAT      EQU G_UPD + 1 + MAX_OBJS * BL_SIZE
G_SCRATCH   EQU G_STAT + 1 + MAX_OBJS * BL_SIZE     ; the object add.to.pic uses (DS:0EAC)
msg_buf     EQU G_SCRATCH + OBJ_SIZE            ; a message, decoded (logic.asm)
msg_buf2    EQU msg_buf + 512                   ; another, for %m in a message
fmt_buf     EQU msg_buf2 + 512                  ; a message formatted for the screen (text.asm)
FMT_SIZE    EQU 1000
parse_buf   EQU fmt_buf + FMT_SIZE              ; the line typed, tidied for the parser (text.asm)
word_at     EQU parse_buf + 80                  ; where each word typed starts in it (10 words)
G_END       EQU word_at + 20
G_ENV       EQU G_END                           ; the sounds' volume envelope (DS:17AE, to 80h; 80 bytes, kept)

; an object (2Bh bytes, laid out as the PC's: Remake_SDL3/src/core/agi.h)
OBJ_SIZE    EQU $2B
O_STEP_TIME EQU $00
O_STEP_CNT  EQU $01
O_NUM       EQU $02
O_X         EQU $03             ; (word) the bottom left corner
O_Y         EQU $05             ; (word)
O_VIEW      EQU $07
O_VIEW_OFS  EQU $08             ; (word) not 0 when it has a view (the view's number + 1)
O_LOOP      EQU $0A
O_LOOPS     EQU $0B
O_LOOP_OFS  EQU $0C             ; (word) the loop's offset in the view
O_CEL       EQU $0E
O_CELS      EQU $0F
O_CEL_OFS   EQU $10             ; (word) the cel's offset in the view (0: none)
O_PREV_CEL  EQU $12             ; (word) the cel drawn last time
O_BLIT      EQU $14             ; (word) not 0 while it is in a list of drawn objects
O_PREV_X    EQU $16
O_PREV_Y    EQU $18
O_XSIZE     EQU $1A             ; (word) the cel's size
O_YSIZE     EQU $1C
O_STEP_SIZE EQU $1E
O_CYC_TIME  EQU $1F
O_CYC_CNT   EQU $20
O_DIR       EQU $21             ; 0 none, 1 up, on clockwise to 8
O_MOTION    EQU $22             ; 0 normal, 1 wander, 2 follow ego, 3 move to
O_CYCLE     EQU $23             ; 0 normal, 1 end of loop, 2 reverse loop, 3 reverse
O_PRIORITY  EQU $24
O_FLAGS     EQU $25             ; (word) below
O_PARM      EQU $27             ; 4 bytes

; O_FLAGS (the low byte)
OF_DRAWN    EQU $01
OF_IGN_BLK  EQU $02
OF_FIX_PRI  EQU $04
OF_IGN_HOR  EQU $08
OF_UPDATE   EQU $10
OF_CYCLING  EQU $20
OF_ANIMATED EQU $40
OF_BLOCKED  EQU $80
; O_FLAGS + 1 (the high byte)
OH_WATER    EQU $01
OH_IGN_OBJS EQU $02
OH_REPOS    EQU $04
OH_LAND     EQU $08
OH_NO_ADV   EQU $10
OH_FIX_LOOP EQU $20
OH_STOPPED  EQU $40

; a logic that is loaded (logic.asm)
LG_SIZE     EQU 16
LG_NUM      EQU 0               ; its number
LG_PAGE     EQU 1               ; the page it starts in
LG_PTR      EQU 2               ; (word) where in that page, at WINDOW
LG_SCAN     EQU 4               ; (word) where running starts (set.scan.start), from its start
LG_MSGS     EQU 6               ; (word) its messages' table, from its start
LG_TEXT     EQU 8               ; (word) where the coded text starts, from its start
LG_END      EQU 10              ; (word) and ends
LG_NMSGS    EQU 12              ; how many messages
LG_KEPT     EQU 13              ; loaded by load.logics (else only for a call)

; a drawn object in a list (objs.asm)
BL_SIZE     EQU 8
BL_OBJ      EQU 0               ; the object's number
BL_X        EQU 1               ; where its saved background is from, and its size
BL_Y        EQU 2
BL_W        EQU 3
BL_H        EQU 4
BL_PAGE     EQU 5               ; where the background under it is saved: the page
BL_PTR      EQU 6               ; (word) and where in it, at WINDOW

; the system variables and flags (AGI Specs names)
V_ROOM      EQU 0
V_PREV_ROOM EQU 1
V_EGO_EDGE  EQU 2
V_SCORE     EQU 3
V_OBJ_TOUCH EQU 4
V_OBJ_EDGE  EQU 5
V_EGO_DIR   EQU 6
V_MAX_SCORE EQU 7
V_FREE_MEM  EQU 8
V_UNKNOWN   EQU 9
V_DELAY     EQU 10
V_SECONDS   EQU 11
V_MINUTES   EQU 12
V_HOURS     EQU 13
V_DAYS      EQU 14
V_EGO_VIEW  EQU 16
V_KEY       EQU 19
V_COMPUTER  EQU 20
V_WIN_TIME  EQU 21
V_SOUND     EQU 22
V_VOLUME    EQU 23
V_INPUT_LEN EQU 24
V_SEL_ITEM  EQU 25
V_MONITOR   EQU 26

F_EGO_WATER EQU 0
F_EGO_HIDDEN EQU 1
F_INPUT     EQU 2
F_EGO_TOUCH EQU 3
F_PARSED    EQU 4
F_NEW_ROOM  EQU 5
F_RESTART   EQU 6
F_SCRIPT_BLOCKED EQU 7
F_SOUND     EQU 9
F_LOGIC0    EQU 11
F_RESTORED  EQU 12
F_INV_SELECT EQU 13
F_MENU      EQU 14
F_NO_CLOSE  EQU 15

; the events (logic.asm)
EV_KEY      EQU 1
EV_DIR      EQU 2
EV_CTRL     EQU 3

; the pages the backgrounds under drawn objects are saved in (in turn)
BLIT_PAGE1  EQU 33
BLIT_PAGE2  EQU 17
BLIT_PAGE3  EQU 12
BLIT_PAGE4  EQU 13
SAVE_PAGE   EQU 8               ; saved games' data (ov_save.asm), at WINDOW:
SV_DS       EQU $0000           ;   DS:0000-05E2 as the PC's (block 1 of a save is DS:0002-05E2)
SV_SCRIPT   EQU $0600           ;   the script (DS:16FD), 2 bytes an entry, 256 at most
SV_OBJS     EQU $0800           ;   the objects (block 2)
SV_OBJECT   EQU $0C00           ;   OBJECT after its header, rooms put in (block 3)
SV_LOGICS   EQU $1000           ;   the logics and where each starts (block 5; DS:097D, 1028 bytes)
SV_FILE     EQU $1500           ;   esxDOS's names, headers and stat
KEEP_PAGE   EQU 92              ; 92-95: the screen buffer kept (show.obj)
PIC_W       EQU 160
PIC_H       EQU 168
