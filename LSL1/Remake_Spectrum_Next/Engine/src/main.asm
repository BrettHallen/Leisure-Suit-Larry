; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; main.asm: the program. It plays the PC game from the player's own files,
; turned into Next files by lslconv (../Converter): LSL1.NEX goes in the LSL1
; folder lslconv writes, and reads the game from there. The NEX holds none
; of the game.
;
; Step 0 (the skeleton): sets up the Next (28 MHz, Layer 2 at 320x256 with
; the 16 EGA colours), loads INDEX.BIN and the whole game (RES.BIN) into
; memory and checks it arrived whole.
; Step 1: a viewer for the game's pictures, drawn as the PC draws them.
;
; Assemble with Boriel's zxbasm (pip install zxbasic):
;   zxbasm --zxnext src/main.asm -o build/main.bin -M build/main.map

#include "defs.asm"

            org $8000

start:
            di
            ld sp, STACK_TOP
            nextreg $07, 3          ; 28 MHz
            xor a
            out ($FE), a            ; a black border
            ld bc, $7FFD            ; the 48K BASIC ROM at 0000h, as esxDOS calls need (and its letters)
            ld a, $10
            out (c), a
            ld b, $1F
            ld a, $04
            out (c), a
            nextreg $50, $FF
            nextreg $51, $FF
            ld hl, $3D00            ; the ROM's letters, 32-127
            ld de, font
            ld bc, 768
            ldir

; ------------------------------------------------------------------ Layer 2

            nextreg $68, $80        ; the ULA off
            nextreg $4A, $00        ; black where no layer has a pixel
            nextreg $70, $10        ; Layer 2 320x256 8-bit, palette offset 0
            nextreg $12, L2_BANK
            nextreg $16, 0
            nextreg $71, 0
            nextreg $17, 0
            nextreg $1C, $0F        ; every clip window from its start
            nextreg $18, 0
            nextreg $18, 159
            nextreg $18, 0
            nextreg $18, 255
            nextreg $15, $00        ; no sprites (yet)
            call set_palette
            call cls
            ld bc, LAYER2_PORT
            ld a, $02
            out (c), a

; ------------------------------------------------------------------ the PC's screen

            ld hl, 0                ; the status line: white, as the game's
            ld bc, 320
            ld e, AGI_TOP
            ld d, 8
            ld a, C_WHITE
            call fill_rect
            ld a, C_WHITE
            ld (tx_bg), a
            ld a, C_BLACK
            ld (tx_fg), a
            ld de, title_text
            ld hl, 8
            ld a, AGI_TOP
            call print_at
            ld a, C_BLACK
            ld (tx_bg), a
            ld a, C_WHITE
            ld (tx_fg), a

            xor a                   ; the 16 colours, 20 pixels each (10 of the game's)
            ld hl, 0
bars:
            push af
            push hl
            ld bc, 20
            ld e, PIC_TOP
            ld d, 48
            call fill_rect
            pop hl
            ld de, 20
            add hl, de
            pop af
            inc a
            cp 16
            jp nz, bars

; ------------------------------------------------------------------ the game's files

            ld de, loading_text
            ld hl, 8
            ld a, PIC_TOP + 64
            call print_at
            ld ix, idx_name
            ld a, IDX_PAGE
            ld b, 1
            call load_file
            jp c, no_index
            nextreg $57, IDX_PAGE
            ld hl, WINDOW
            ld de, idx_magic
            ld b, 8
check_magic:
            ld a, (de)
            cp (hl)
            jp nz, bad_index
            inc hl
            inc de
            djnz check_magic
            ld a, (WINDOW + IX_PAGES)
            ld (res_pages), a
            cp RES_MAX + 1
            jp nc, too_big
            ld hl, (WINDOW + IX_SUM)
            ld (res_sum), hl

            ld ix, res_name         ; RES.BIN: the whole game, into pages 34 on
            ld a, (res_pages)
            ld b, a
            ld a, RES_PAGE
            call load_file
            jp c, no_res
            ld hl, res_pages
            cp (hl)
            jp nz, short_res
            call res_checksum
            ld hl, (res_sum)
            or a
            sbc hl, de
            jp nz, bad_sum

; ------------------------------------------------------------------ ready to draw

            ld e, T_FILE            ; the pen shapes
            ld a, F_PENS
            call res_find
            jp c, bad_index
            ld hl, pen_tab
            ld b, 128
copy_pens:
            call pic_byte
            ld (hl), a
            inc hl
            djnz copy_pens
            nextreg $57, IDX_PAGE   ; the pictures there are
            ld hl, WINDOW + IX_TABLES + T_PICTURE * 256 * IX_ENTRY
            ld de, pic_list
            ld bc, 0                ; B: the count, C: the number
find_pics:
            ld a, (hl)
            cp $FF
            jp z, fp_next
            ld a, c
            ld (de), a
            inc de
            inc b
fp_next:
            push de
            ld de, IX_ENTRY
            add hl, de
            pop de
            inc c
            jp nz, find_pics
            ld a, b
            ld (pic_count), a
            or a
            jp z, bad_index
            nextreg $50, BUF_PAGE   ; the screen buffer in slots 0-3 from now on
            nextreg $51, BUF_PAGE + 1
            nextreg $52, BUF_PAGE + 2
            nextreg $53, BUF_PAGE + 3
            call make_rows
            jp viewer

; ------------------------------------------------------------------ what can go wrong

no_index:
            ld de, no_index_text
            jp fail
bad_index:
            ld de, bad_index_text
            jp fail
too_big:
            ld de, too_big_text
            jp fail
no_res:
            ld de, no_res_text
            jp fail
short_res:
            ld de, short_res_text
            jp fail
bad_sum:
            ld de, bad_sum_text
fail:
            ld a, C_RED
            out ($FE), a            ; (a red border)
            ld a, C_YELLOW
            ld (tx_fg), a
            ld hl, 8
            ld a, PIC_TOP + 80
stop_with:
            call print_at
main_loop:
            call frame_done
            call idle
            jp main_loop

; the main loop's round is done (the test's model counts these)
frame_done:
            ret

; DE = the sum of RES.BIN's bytes (as loaded), mod 65536
res_checksum:
            ld de, 0
            ld a, (res_pages)
            ld b, a
            ld a, RES_PAGE
rc_page:
            push bc
            push af
            nextreg $57, a
            ld hl, WINDOW
            ld bc, $2000
rc_byte:
            ld a, (hl)
            add a, e
            ld e, a
            jp nc, rc_next
            inc d
rc_next:
            inc hl
            dec bc
            ld a, b
            or c
            jp nz, rc_byte
            pop af
            inc a
            pop bc
            djnz rc_page
            ret

; ------------------------------------------------------------------ the picture viewer (step 1)
;
; Shows the game's pictures one at a time, drawn by picture.asm as the PC
; draws them. O / P or the cursor keys: the picture before / after.
; Space: the visual screen or the priority screen.

viewer:
            call cls
            ld hl, 0                ; the input line's hint, under the picture
            ld (tx_x), hl
            ld a, AGI_TOP + 184
            ld (tx_y), a
            ld hl, hint_text
            call print
vw_draw:
            ld a, (view_idx)
            ld e, a
            ld d, 0
            ld hl, pic_list
            add hl, de
            ld a, (hl)
            call pic_draw
vw_show:
            ld a, (view_pri)
            call buf_show
            call status_line
vw_key:
            call wait_key
            bit 2, a
            jp nz, vw_toggle
            bit 0, a
            jp nz, vw_next
            ld a, (view_idx)        ; the one before (from the first: the last)
            or a
            jp nz, vw_prev
            ld a, (pic_count)
vw_prev:
            dec a
            ld (view_idx), a
            jp vw_draw
vw_next:
            ld a, (pic_count)
            ld b, a
            ld a, (view_idx)
            inc a
            cp b
            jp c, vw_set
            xor a
vw_set:
            ld (view_idx), a
            jp vw_draw
vw_toggle:
            ld a, (view_pri)
            xor 1
            ld (view_pri), a
            jp vw_show

; the status line: "Picture n (i of N)", and which screen
status_line:
            ld hl, 0
            ld bc, 320
            ld e, AGI_TOP
            ld d, 8
            ld a, C_WHITE
            call fill_rect
            ld a, C_WHITE
            ld (tx_bg), a
            ld a, C_BLACK
            ld (tx_fg), a
            ld de, pic_text
            ld hl, 8
            ld a, AGI_TOP
            call print_at
            ld a, (view_idx)
            ld e, a
            ld d, 0
            ld hl, pic_list
            add hl, de
            ld l, (hl)
            ld h, 0
            call print_num
            ld hl, of_text1
            call print
            ld a, (view_idx)
            inc a
            ld l, a
            ld h, 0
            call print_num
            ld hl, of_text2
            call print
            ld a, (pic_count)
            ld l, a
            ld h, 0
            call print_num
            ld hl, of_text3
            call print
            ld hl, 216
            ld (tx_x), hl
            ld hl, vis_text
            ld a, (view_pri)
            or a
            jp z, sl_which
            ld hl, pri_text
sl_which:
            call print
            ld a, C_BLACK
            ld (tx_bg), a
            ld a, C_WHITE
            ld (tx_fg), a
            ret

; ------------------------------------------------------------------ the keys

; A = the viewer's keys down: bit 0 next (P, cursor right), bit 1 before
; (O, cursor left), bit 2 Space
read_keys:
            ld c, 0
            ld a, $DF               ; P (bit 0), O (bit 1)
            in a, ($FE)
            cpl
            and 3
            ld c, a
            ld a, $FE               ; Caps Shift
            in a, ($FE)
            rrca
            jp c, rk_space          ; (not held)
            ld a, $EF               ; Caps + 8: right
            in a, ($FE)
            and $04
            jp nz, rk_left
            set 0, c
rk_left:
            ld a, $F7               ; Caps + 5: left
            in a, ($FE)
            and $10
            jp nz, rk_space
            set 1, c
rk_space:
            ld a, $7F
            in a, ($FE)
            rrca
            jp c, rk_done
            set 2, c
rk_done:
            ld a, c
            ret

; wait for every key to be let go, then for one to be pressed: A = read_keys
wait_key:
            call frame_done
            call idle
            call read_keys
            or a
            jp nz, wait_key
wk_down:
            call frame_done
            call idle
            call read_keys
            or a
            jp z, wk_down
            ret

#include "sys.asm"
#include "screen.asm"
#include "picture.asm"

title_text:     db "Leisure Suit Larry  -  Spectrum Next", 0
loading_text:   db "Loading your game...", 0
hint_text:      db "O/P, cursor: picture   Space: priority", 0
pic_text:       db "Picture ", 0
of_text1:       db "  (", 0
of_text2:       db " of ", 0
of_text3:       db ")", 0
vis_text:       db "visual  ", 0
pri_text:       db "priority", 0
no_index_text:  db "Can't read INDEX.BIN: run lslconv", 0
bad_index_text: db "INDEX.BIN is from another lslconv", 0
too_big_text:   db "RES.BIN is too big for this Next", 0
no_res_text:    db "Can't read RES.BIN: run lslconv", 0
short_res_text: db "RES.BIN is shorter than it says", 0
bad_sum_text:   db "RES.BIN didn't load right (sum)", 0
idx_name:       db "INDEX.BIN", 0
res_name:       db "RES.BIN", 0
idx_magic:      db "LSL1IDX", 2

res_pages:  db 0
pic_count:  db 0
view_idx:   db 0
view_pri:   db 0
pic_list:   ds 256
res_sum:    dw 0
font:       ds 768
code_end:

            org $DF00
vectors:    ds 32                   ; (the interrupts' table, for later)
vectors_end:

            end start
