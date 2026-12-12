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
; Step 1: a viewer for the game's pictures, drawn as the PC draws them
; (now LSL1VIEW.NEX, src/viewer.asm: the code is here, under VIEWER).
; Step 2: the views too, animated.
;
; Assemble with Boriel's zxbasm (pip install zxbasic):
;   zxbasm --zxnext src/main.asm -o build/main.bin -M build/main.map

#include "defs.asm"
#include "data.asm"
#include "ovl.asm"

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
            ld hl, $3D00            ; the ROM's letters, 32-127, until the IBM font's
            ld de, font + 32 * 8    ; arrive (if lslconv found it)
            ld bc, 768
            ldir
            ld hl, arrows
            ld de, font + 24 * 8
            ld bc, 32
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
            ld a, (rom_font)        ; (LSL1N.NEX: the Next's own letters)
            or a
            jp nz, no_font
            ld e, T_FILE            ; the IBM font's letters 0-127, if lslconv found it
            ld a, F_FONT
            call res_find
            jp c, no_font
            ld hl, (res_len)        ; (empty: lslconv found none)
            ld a, h
            or l
            jp z, no_font
            ld hl, font
            ld bc, 1024
copy_font:
            call pic_byte
            ld (hl), a
            inc hl
            dec bc
            ld a, b
            or c
            jp nz, copy_font
no_font:
#ifdef VIEWER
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
            nextreg $57, IDX_PAGE   ; the views there are
            ld hl, WINDOW + IX_TABLES + T_VIEW * 256 * IX_ENTRY
            ld de, view_list
            ld bc, 0
find_views:
            ld a, (hl)
            cp $FF
            jp z, fv_next
            ld a, c
            ld (de), a
            inc de
            inc b
fv_next:
            push de
            ld de, IX_ENTRY
            add hl, de
            pop de
            inc c
            jp nz, find_views
            ld a, b
            ld (view_count), a
            or a
            jp z, bad_index
#endif
            nextreg $50, BUF_PAGE   ; the screen buffer in slots 0-3 from now on
            nextreg $51, BUF_PAGE + 1
            nextreg $52, BUF_PAGE + 2
            nextreg $53, BUF_PAGE + 3
            call make_rows
#ifdef VIEWER
            jp viewer               ; (LSL1VIEW.NEX: src/viewer.asm)
#endif

; ------------------------------------------------------------------ the game

game:
            call cls
            call agi_init
            jp c, game_stopped
agi_loop:
            call agi_cycle
            call agi_stopped
            jp z, agi_loop
game_stopped:
            ld a, (agi_quit)
            or a
            jp z, game_failed
            di                      ; quit: the PC went back to DOS; the Next
            nextreg $02, $01        ; starts again (a soft reset, as Lemmings does)
gq_stop:
            jr gq_stop
game_failed:
            call dirty_show
            ld a, C_RED
            out ($FE), a
            ld a, C_YELLOW
            ld (tx_fg), a
            xor a
            ld (tx_bg), a
            ld hl, 8                ; "Stopped: error E (N)" on the bottom line
            ld (tx_x), hl
            ld a, AGI_TOP + 200 + 8
            ld (tx_y), a
            ld hl, stopped_text
            call print
            ld a, (agi_error)
            ld l, a
            ld h, 0
            call print_num
            ld hl, about_text
            call print
            ld a, (agi_error + 1)
            ld l, a
            ld h, 0
            call print_num
            ld de, close_text
            ld hl, (tx_x)
            ld a, (tx_y)
            jp stop_with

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

#ifdef VIEWER
; ------------------------------------------------------------------ the viewer (steps 1 and 2)
;
; Shows the game's pictures (drawn by picture.asm as the PC draws them) or
; its views (view.asm), one at a time. V switches between them.
;   pictures: O / P or cursor left / right: the picture before / after;
;             Space: the visual screen or the priority screen
;   views:    O / P or cursor left / right: the view before / after;
;             Q / A or cursor up / down: the loop; Space: stop or start the
;             animation; M: the next cel; B: the background colour

viewer:
            call cls
            ld de, hint_pics
            call hints
            call show_pic
vw_frame:
            call wait_frame
            call read_keys          ; C = the keys just pressed
            ld b, a
            ld a, (keys_last)
            cpl
            and b
            ld c, a
            ld a, b
            ld (keys_last), a
            ld a, (view_mode)
            or a
            jp nz, vv_frame
            ; ---- the pictures
            ld a, c
            and K_V
            jp nz, to_views
            ld a, c
            and K_SPACE
            jp nz, vp_toggle
            ld a, c
            and K_RIGHT
            jp nz, vp_next
            ld a, c
            and K_LEFT
            jp z, vw_frame
            ld hl, view_idx
            ld a, (pic_count)
            call step_back
            call show_pic
            jp vw_frame
vp_next:
            ld hl, view_idx
            ld a, (pic_count)
            call step_on
            call show_pic
            jp vw_frame
vp_toggle:
            ld a, (view_pri)
            xor 1
            ld (view_pri), a
            call show_buf
            jp vw_frame
to_views:
            ld a, 1
            ld (view_mode), a
            ld de, hint_views
            call hints
            call new_view
            jp vw_frame
            ; ---- the views
vv_frame:
            ld a, c
            and K_V
            jp nz, to_pics
            ld a, c
            and K_RIGHT
            jp nz, vv_next
            ld a, c
            and K_LEFT
            jp nz, vv_prev
            ld a, c
            and K_DOWN
            jp nz, vv_loop_on
            ld a, c
            and K_UP
            jp nz, vv_loop_back
            ld a, c
            and K_SPACE
            jp nz, vv_stop
            ld a, c
            and K_BACK
            jp nz, vv_back
            ld a, c
            and K_M
            jp nz, vv_cel
            ld a, (anim_stop)       ; the animation: a cel every ANIM_FRAMES frames
            or a
            jp nz, vw_frame
            ld hl, anim_count
            inc (hl)
            ld a, (hl)
            cp ANIM_FRAMES
            jp c, vw_frame
vv_cel:
            xor a
            ld (anim_count), a
            ld hl, cel_idx
            ld a, (cel_count)
            call step_on
            call show_cel
            jp vw_frame
vv_next:
            ld hl, vv_idx
            ld a, (view_count)
            call step_on
            call new_view
            jp vw_frame
vv_prev:
            ld hl, vv_idx
            ld a, (view_count)
            call step_back
            call new_view
            jp vw_frame
vv_loop_on:
            ld hl, loop_idx
            ld a, (view_loops)
            call step_on
            call new_loop
            jp vw_frame
vv_loop_back:
            ld hl, loop_idx
            ld a, (view_loops)
            call step_back
            call new_loop
            jp vw_frame
vv_stop:
            ld a, (anim_stop)
            xor 1
            ld (anim_stop), a
            jp vw_frame
vv_back:
            ld a, (view_bg)
            inc a
            and 15
            ld (view_bg), a
            call show_cel
            jp vw_frame
to_pics:
            xor a
            ld (view_mode), a
            ld de, hint_pics
            call hints
            call show_pic
            jp vw_frame

; (HL) = (HL) + 1, back to 0 at A / (HL) = (HL) - 1, from 0 to A - 1
step_on:
            ld b, a
            ld a, (hl)
            inc a
            cp b
            jp c, so_set
            xor a
so_set:
            ld (hl), a
            ret
step_back:
            ld b, a
            ld a, (hl)
            or a
            jp nz, sb_set
            ld a, b
sb_set:
            dec a
            ld (hl), a
            ret

; the picture view_idx, drawn and shown
show_pic:
            ld a, (view_idx)
            ld e, a
            ld d, 0
            ld hl, pic_list
            add hl, de
            ld a, (hl)
            call pic_draw
show_buf:
            ld a, (view_pri)
            call buf_show
            jp status_pic

; the view vv_idx from its first loop / the loop loop_idx from its first cel
new_view:
            xor a
            ld (loop_idx), a
            ld a, (vv_idx)
            ld e, a
            ld d, 0
            ld hl, view_list
            add hl, de
            ld a, (hl)
            call view_open
new_loop:
            xor a
            ld (cel_idx), a
            ld (anim_count), a
            ld a, (loop_idx)
            call loop_open
; the cel cel_idx, drawn in the middle of the picture on the background colour
show_cel:
            ld a, (view_bg)
            call draw_cel_mid
            xor a
            call buf_show
            jp status_view

; BUF all colour A (priority 4), then the cel cel_idx of the open loop in
; the middle of it
draw_cel_mid:
            or $40
            ld hl, BUF
            ld de, BUF + 1
            ld bc, BUF_SIZE - 1
            ld (hl), a
            ldir
            ld a, (cel_idx)
            call cel_open
            ld a, (cel_w)
            ld b, a
            ld a, BUF_W
            sub b
            srl a
            ld b, a
            ld a, (cel_h)
            ld c, a
            ld a, BUF_H
            sub c
            jp nc, dcm_y
            xor a
dcm_y:
            srl a
            ld c, a
            jp cel_draw

; the two hint lines under the picture: DE = their text (two, one after the other)
hints:
            push de
            ld hl, 0
            ld bc, 320
            ld e, AGI_TOP + 176
            ld d, 24
            xor a
            call fill_rect
            pop de
            ld hl, 0
            ld a, AGI_TOP + 184
            call print_at
            inc hl
            ex de, hl
            ld hl, 0
            ld a, AGI_TOP + 192
            jp print_at

; the status line: white, A's text in black from column 8
status_start:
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
            ld hl, 8
            ld (tx_x), hl
            ld a, AGI_TOP
            ld (tx_y), a
            ret
status_end:
            ld a, C_BLACK
            ld (tx_bg), a
            ld a, C_WHITE
            ld (tx_fg), a
            ret

; HL = (HL), then the text at DE (keeps nothing)
num_text:
            ld l, (hl)
            ld h, 0
            push de
            call print_num
            pop hl
            jp print

; "Picture n (i of N)", and which screen
status_pic:
            call status_start
            ld hl, pic_text
            call print
            ld a, (view_idx)
            ld e, a
            ld d, 0
            ld hl, pic_list
            add hl, de
            ld de, of_text1
            call num_text
            ld a, (view_idx)
            inc a
            ld (sp_tmp), a
            ld hl, sp_tmp
            ld de, of_text2
            call num_text
            ld hl, pic_count
            ld de, of_text3
            call num_text
            ld hl, 216
            ld (tx_x), hl
            ld hl, vis_text
            ld a, (view_pri)
            or a
            jp z, sl_which
            ld hl, pri_text
sl_which:
            call print
            jp status_end

; "View n  loop l/L  cel c/C"
status_view:
            call status_start
            ld hl, view_text
            call print
            ld a, (vv_idx)
            ld e, a
            ld d, 0
            ld hl, view_list
            add hl, de
            ld de, loop_text
            call num_text
            ld a, (loop_idx)
            inc a
            ld (sp_tmp), a
            ld hl, sp_tmp
            ld de, slash_text
            call num_text
            ld hl, view_loops
            ld de, cel_text
            call num_text
            ld a, (cel_idx)
            inc a
            ld (sp_tmp), a
            ld hl, sp_tmp
            ld de, slash_text
            call num_text
            ld hl, cel_count
            ld de, blank_text
            call num_text
            jp status_end

; ------------------------------------------------------------------ the keys

; A = the viewer's keys down (K_ bits)
read_keys:
            ld c, 0
            ld a, $DF               ; P (bit 0), O (bit 1)
            in a, ($FE)
            cpl
            and 3
            ld c, a                 ; (K_RIGHT, K_LEFT)
            ld a, $FB               ; Q
            in a, ($FE)
            rrca
            jp c, rk_a
            set 3, c                ; K_UP
rk_a:
            ld a, $FD               ; A
            in a, ($FE)
            rrca
            jp c, rk_v
            set 4, c                ; K_DOWN
rk_v:
            ld a, $FE               ; V (bit 4), Caps Shift (bit 0)
            in a, ($FE)
            bit 4, a
            jp nz, rk_caps
            set 5, c                ; K_V
rk_caps:
            rrca
            jp c, rk_space          ; (Caps Shift not held: no cursor keys)
            ld a, $EF               ; Caps + 8 right, 7 up, 6 down
            in a, ($FE)
            cpl
            ld b, a
            bit 2, b
            jp z, rk_7
            set 0, c
rk_7:
            bit 3, b
            jp z, rk_6
            set 3, c
rk_6:
            bit 4, b
            jp z, rk_5
            set 4, c
rk_5:
            ld a, $F7               ; Caps + 5: left
            in a, ($FE)
            and $10
            jp nz, rk_space
            set 1, c
rk_space:
            ld a, $7F               ; Space (bit 0), M (bit 2), B (bit 4)
            in a, ($FE)
            cpl
            ld b, a
            bit 0, b
            jp z, rk_m
            set 2, c                ; K_SPACE
rk_m:
            bit 2, b
            jp z, rk_b
            set 6, c                ; K_M
rk_b:
            bit 4, b
            jp z, rk_done
            set 7, c                ; K_BACK
rk_done:
            ld a, c
            ret

#endif

#include "sys.asm"
#include "screen.asm"
#include "resource.asm"
#include "picture.asm"
#include "view.asm"
#include "agi.asm"
#include "logic.asm"
#include "cmds.asm"
#include "objs.asm"
#include "text.asm"
#include "sound.asm"
#include "host.asm"

title_text:     db "Leisure Suit Larry  -  Spectrum Next", 0
loading_text:   db "Loading your game...", 0
#ifdef VIEWER
hint_pics:      db "O/P or ", 27, 26, ": picture  Space: priority", 0
                db "V: the views", 0
hint_views:     db "O/P or ", 27, 26, ": view  Q/A or ", 24, 25, ": loop", 0
                db "Space: stop  M: cel  B: back  V: pics", 0
pic_text:       db "Picture ", 0
of_text1:       db "  (", 0
of_text2:       db " of ", 0
of_text3:       db ")", 0
vis_text:       db "visual  ", 0
pri_text:       db "priority", 0
view_text:      db "View ", 0
loop_text:      db "   loop ", 0
cel_text:       db "   cel ", 0
slash_text:     db "/", 0
blank_text:     db "  ", 0
#endif
no_index_text:  db "Can't read INDEX.BIN: run lslconv", 0
bad_index_text: db "INDEX.BIN is from another lslconv", 0
too_big_text:   db "RES.BIN is too big for this Next", 0
no_res_text:    db "Can't read RES.BIN: run lslconv", 0
short_res_text: db "RES.BIN is shorter than it says", 0
bad_sum_text:   db "RES.BIN didn't load right (sum)", 0
stopped_text:   db "Stopped: error ", 0
about_text:     db " (", 0
close_text:     db ")", 0
idx_name:       db "INDEX.BIN", 0
res_name:       db "RES.BIN", 0
idx_magic:      db "LSL1IDX", 3

res_pages:  db 0
#ifdef VIEWER
pic_count:  db 0
view_idx:   db 0
view_pri:   db 0
view_mode:  db 0
view_count: db 0
vv_idx:     db 0
loop_idx:   db 0
cel_idx:    db 0
anim_stop:  db 0
anim_count: db 0
view_bg:    db C_GREY
keys_last:  db $FF
sp_tmp:     db 0
pic_list:   ds 256
view_list:  ds 256
#endif
res_sum:    dw 0
rom_font:   db 0                    ; 1: keep the ROM's letters (make_nex.py sets it for LSL1N.NEX)
font:       ds 1024                 ; letters 0-127, 8 bytes each
code_end:

            org $DF00
vectors:    dw other_isr, other_isr, other_isr, ctc_isr     ; hardware IM2: line, UART 0 Rx, UART 1 Rx, CTC 0
            dw other_isr, other_isr, other_isr, other_isr   ; CTC 1-4
            dw other_isr, other_isr, other_isr, other_isr   ; CTC 5-7, ULA
            dw other_isr, other_isr, other_isr, other_isr   ; UART 0 Tx, UART 1 Tx, (spare)
vectors_end:

            end start
