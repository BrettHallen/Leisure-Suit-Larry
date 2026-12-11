; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; text.asm: message boxes, text on the screen, the status and input lines,
; and waiting for keys. A port of AGI v2.917's text code (AGI 1CE8h print,
; 1F93h formatting, 2250h display, 34BDh status line, 3652h input line,
; 4482h-4618h key waits); Remake_SDL3's text.c is the same in C.
;
; The PC writes text straight onto the screen, not into the picture
; buffer, and so does this: onto Layer 2, in the PC's 40x25 grid of 8x8
; letters. A message box is put away by showing that part of the buffer
; again, as the PC does (AGI 5544h).
;
; The parser, menus and the inventory screen come in step 5.

TEXT_ROWS   EQU 25
TEXT_COLS   EQU 40

text_init:
            ld a, 21
            ld (status_row), a
            ld a, 23
            ld (input_row), a
            xor a
            ld (pic_row), a
            ld (status_on), a
            ld (cursor_char), a
            ld (window_open), a
            ld (line_len), a
            ld (line_buf), a
            ld (prev_line), a
            ld b, 15
            xor a
            jp text_set_attr

; AGI 770Eh: B = the colour, A = the background
text_set_attr:
            and $0F
            ld (attr_bg), a
            ld a, b
            and $0F
            ld (attr_fg), a
; tx_fg, tx_bg from them (AGI 773Ch): in graphics mode any background but
; black is black on white
attr_apply:
            ld a, (text_mode)
            or a
            jp nz, aa_text
            ld a, (attr_bg)
            or a
            jp z, aa_plain
            xor a
            ld (tx_fg), a
            ld a, C_WHITE
            ld (tx_bg), a
            ret
aa_plain:
            ld (tx_bg), a
            ld a, (attr_fg)
            ld (tx_fg), a
            ret
aa_text:
            ld a, (attr_bg)
            ld (tx_bg), a
            ld a, (attr_fg)
            ld (tx_fg), a
            ret

; B = a row, C = a column, HL = text: written there (a new line goes back
; to column 0 of the next row)
put_text:
            ld a, (hl)
            or a
            ret z
            inc hl
            cp 10
            jp z, pt_newline
            ld e, a
            ld a, c
            cp TEXT_COLS
            jp c, pt_put
            inc b
            ld c, 0
pt_put:
            ld a, b
            cp TEXT_ROWS
            ret nc
            push hl
            push bc
            ld a, e
            call text_char
            pop bc
            pop hl
            inc c
            jp put_text
pt_newline:
            inc b
            ld c, 0
            jp put_text

; A = a letter at row B, column C, in tx_fg on tx_bg
text_char:
            and $7F
            cp 32
            jp nc, tc_ok
            cp 24                   ; (the arrows are letters 24-27)
            jp c, tc_space
            cp 28
            jp c, tc_ok
tc_space:
            ld a, ' '
tc_ok:
            push af
            ld l, c                 ; x = column * 8
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            ld (tx_x), hl
            ld a, b
            add a, a
            add a, a
            add a, a
            add a, AGI_TOP
            ld (tx_y), a
            pop af
            jp draw_char

; ------------------------------------------------------------------ formatting (AGI 1F93h)

; HL = a message, A = the widest a line may be: into fmt_buf with %v %m
; %o %w %s %g filled in and broken into lines at the last space. Returns
; fmt_lines and fmt_width.
msg_format:
            ld (wf_max), a
            ld de, fmt_buf
            ld (wf_at), de
            xor a
            ld (wf_col), a
            ld (wf_lines), a
            ld (wf_width), a
            ld (wf_depth), a
            ld de, 0
            ld (wf_space), de       ; (0: none)
            call wf_text
            ld hl, (wf_at)
            ld (hl), 0
            call wf_newline
            ld a, (wf_lines)
            ld (fmt_lines), a
            ld a, (wf_width)
            ld (fmt_width), a
            ret

; HL = the text to add
wf_text:
            ld a, (wf_lines)
            cp 20                   ; (19 lines at most: DS:0D09 - 1)
            ret nc
            ld a, (wf_max)
            ld b, a
            ld a, (wf_col)
            cp b
            jp c, wf_room
            ; the line is full (AGI 2191h)
            ld de, (wf_space)
            ld a, d
            or e
            jp nz, wf_break
            ld a, 10
            call wf_put
            call wf_newline
            jp wf_text
wf_break:
            push hl                 ; at the last space: the spaces after it go
            ex de, hl               ; HL: the space
            ld (hl), 10
            inc hl
            ld d, h
            ld e, l                 ; DE: where the rest goes
wf_skip_sp:
            push de
            ld de, (wf_at)
            or a
            push hl
            sbc hl, de
            pop hl
            pop de
            jp nc, wf_moved         ; (none left)
            ld a, (hl)
            cp ' '
            jp nz, wf_move
            inc hl
            jp wf_skip_sp
wf_move:
            push de
            ld de, (wf_at)
            or a
            push hl
            sbc hl, de
            pop hl
            pop de
            jp nc, wf_moved
            ld a, (hl)
            ld (de), a
            inc hl
            inc de
            jp wf_move
wf_moved:
            ld (wf_at), de
            call wf_newline         ; (col 0)
            ld hl, (wf_at)          ; col = what moved down
            ld de, (wf_space)
            inc de
            or a
            sbc hl, de
            ld a, l
            ld (wf_col), a
            ld hl, 0
            ld (wf_space), hl
            pop hl
            jp wf_text
wf_room:
            ld a, (hl)
            or a
            ret z
            ld b, a
            ld a, (text_escape)     ; DS:0D0D: the next letter as it is
            cp b
            jp nz, wf_not_esc
            inc hl
            ld a, (hl)
            or a
            ret z
            inc hl
            call wf_put
            ld a, (wf_col)
            inc a
            ld (wf_col), a
            jp wf_text
wf_not_esc:
            inc hl
            ld a, b
            cp 10
            jp nz, wf_not_nl
            call wf_put
            call wf_newline
            jp wf_text
wf_not_nl:
            cp ' '
            jp nz, wf_not_sp
            ld de, (wf_at)
            ld (wf_space), de
            jp wf_letter
wf_not_sp:
            cp '%'
            jp nz, wf_letter
            ld a, (hl)
            or a
            ld a, '%'
            jp z, wf_letter
            ld a, (hl)              ; %x: the letter, then a number
            ld (wf_kind), a
            inc hl
            call wf_number
            ld (wf_num), a
            ld a, (wf_kind)
            cp 'v'
            jp z, wf_v
            cp 'm'
            jp z, wf_m
            cp 'g'
            jp z, wf_g
            cp 's'
            jp z, wf_s
            cp 'o'
            jp z, wf_o
            jp wf_text              ; (%w: with the parser; others: nothing)
wf_letter:
            call wf_put
            ld a, (wf_col)
            inc a
            ld (wf_col), a
            jp wf_text

; HL: digits: A = their number (HL past them)
wf_number:
            ld c, 0
wn_digit:
            ld a, (hl)
            sub '0'
            jp c, wn_end
            cp 10
            jp nc, wn_end
            ld b, a
            ld a, c
            add a, a
            add a, a
            add a, c
            add a, a
            add a, b
            ld c, a
            inc hl
            jp wn_digit
wn_end:
            ld a, c
            ret

wf_v:                               ; %v: a variable, %vN|W: W digits at least
            ld c, 0
            ld a, (hl)
            cp '|'
            jp nz, wfv_w
            inc hl
            call wf_number
            ld c, a
wfv_w:
            push hl
            ld a, (wf_num)
            ld l, a
            ld h, G_VARS >> 8
            ld a, (hl)
            ld hl, wf_tmp
            call num_text_w
            ld hl, wf_tmp
            call wf_insert
            pop hl
            jp wf_text
wf_m:                               ; %m: a message of this logic
            push hl
            ld a, (wf_depth)
            or a
            jp nz, wf_skip_m
            ld hl, msg_buf2
            ld (msg_dst), hl
            ld a, (wf_num)
            call msg_get
            ld hl, msg_buf
            ld (msg_dst), hl
            ld hl, msg_buf2
            call wf_insert
wf_skip_m:
            pop hl
            jp wf_text
wf_g:                               ; %g: a message of logic 0
            push hl
            ld a, (wf_depth)
            or a
            jp nz, wf_skip_m
            ld hl, msg_buf2
            ld (msg_dst), hl
            xor a
            call lg_find
            jp c, wf_g_none
            ld a, (wf_num)
            ld c, a
            call msg_of
wf_g_none:
            ld hl, msg_buf
            ld (msg_dst), hl
            ld hl, msg_buf2
            call wf_insert
            pop hl
            jp wf_text
wf_s:                               ; %s: a string
            push hl
            ld a, (wf_num)
ws_mod:
            cp 24
            jp c, ws_ok
            sub 24
            jp ws_mod
ws_ok:
            call string_addr
            call wf_insert
            pop hl
            jp wf_text
wf_o:                               ; %o: the inventory item in a variable
            push hl
            ld a, (wf_num)
            ld l, a
            ld h, G_VARS >> 8
            ld a, (hl)
            call item_name
            call wf_insert
            pop hl
            jp wf_text

; HL = text to format in where %x was
wf_insert:
            ld a, (wf_depth)
            inc a
            ld (wf_depth), a
            call wf_text
            ld a, (wf_depth)
            dec a
            ld (wf_depth), a
            ret

; A into fmt_buf (not past its end)
wf_put:
            push hl
            push de
            ld hl, (wf_at)
            ld de, fmt_buf + FMT_SIZE - 1
            push hl
            or a
            sbc hl, de
            pop hl
            jp nc, wp_full
            ld (hl), a
            inc hl
            ld (wf_at), hl
wp_full:
            pop de
            pop hl
            ret

; AGI 234Eh: a line ends
wf_newline:
            ld a, (wf_lines)
            inc a
            ld (wf_lines), a
            ld a, (wf_width)
            ld b, a
            ld a, (wf_col)
            cp b
            jp c, wn_narrower
            ld (wf_width), a
wn_narrower:
            xor a
            ld (wf_col), a
            ret

; A = a number, C = the digits at least, HL = where: as text (0 after it)
num_text_w:
            push hl
            ld hl, nt_digits + 2
            ld b, 3
ntw_div:
            push hl
            push bc
            ld l, a
            ld h, 0
            ld c, 10
            call div16_8
            pop bc
            add a, '0'
            ex de, hl               ; (DE: the quotient)
            pop hl
            ld (hl), a
            dec hl
            ld a, e
            djnz ntw_div
            pop de                  ; DE: where it goes
            ld hl, nt_digits        ; drop leading 0s, but keep C digits (and 1)
            ld b, 3
ntw_lead:
            ld a, b
            cp 1
            jp z, ntw_copy
            cp c
            jp z, ntw_copy
            jp c, ntw_copy
            ld a, (hl)
            cp '0'
            jp nz, ntw_copy
            inc hl
            dec b
            jp ntw_lead
ntw_copy:
            ld a, c                 ; (more than 3 wanted: 0s first)
            sub 4
            jp c, ntw_digits
            inc a
ntw_zero:
            ex af, af'
            ld a, '0'
            ld (de), a
            inc de
            ex af, af'
            dec a
            jp nz, ntw_zero
ntw_digits:
            ld a, (hl)
            ld (de), a
            inc hl
            inc de
            djnz ntw_digits
            xor a
            ld (de), a
            ret

nt_digits:  ds 3

; A = an inventory item: HL = its name (OBJECT, decoded) in item_buf
item_name:
            ld hl, agi_nitems
            cp (hl)
            ld hl, item_buf
            ld (hl), 0
            ret nc
            ld l, a                 ; its entry: 3 + 3 * n: the name's offset (+ 3)
            ld h, 0
            ld d, h
            ld e, l
            add hl, hl
            add hl, de
            inc hl
            inc hl
            inc hl
            push hl
            ex de, hl
            call obj_open
            pop hl
            call obj_seek
            call obj_byte
            ld e, a
            call obj_byte
            ld d, a
            ld hl, 3
            add hl, de
            call obj_seek
            ld hl, item_buf
            ld b, 39
in_copy:
            call obj_byte
            ld (hl), a
            or a
            jp z, in_end
            inc hl
            djnz in_copy
            ld (hl), 0
in_end:
            ld hl, item_buf
            ret

; OBJECT: ready to read (res_find)
obj_open:
            ld e, T_FILE
            ld a, 1
            jp res_find
; HL = an offset in OBJECT: the next obj_byte reads from there
obj_seek:
            push hl
            ex de, hl
            call res_seek
            pop hl
            ld c, 11
            call div16_8
            ld (avis_i), a
            ret

wf_max:     db 0
wf_at:      dw 0
wf_col:     db 0
wf_lines:   db 0
wf_width:   db 0
wf_space:   dw 0
wf_depth:   db 0
wf_kind:    db 0
wf_num:     db 0
wf_tmp:     ds 8
fmt_lines:  db 0
fmt_width:  db 0
item_buf:   ds 40

; ------------------------------------------------------------------ message boxes (AGI 1CE8h)

; HL = a message, B = its row, C = its column, A = its width (FFh: the
; middle, 30 wide): in a box, waiting for Enter or Esc (or v21's time).
; A = 1 for Enter (or the time ran out), 0 for Esc.
text_print:
            push af
            push bc
            push hl
            ld a, (window_open)
            or a
            call nz, text_close_window
            pop hl
            pop bc
            pop af
            call window_open_at
            ld a, (G_FLAGS + F_NO_CLOSE)
            or a
            jp z, tp_wait
            xor a                   ; f15: the box stays up, no wait
            ld (G_FLAGS + F_NO_CLOSE), a
            inc a
            ret
tp_wait:
            call dirty_show
            ld a, (G_VARS + V_WIN_TIME)
            or a
            jp nz, tp_timed
            call key_wait_enter_esc
            ld (tp_result), a
            jp tp_close
tp_timed:
            ld l, a                 ; until ticks + v21 * 10
            ld h, 0
            ld de, 10
            call mul16
            ld de, (agi_ticks)
            add hl, de
            ld (tp_until), hl
tp_tick:
            ld hl, (agi_ticks)      ; (the low words: it's never long)
            ld de, (tp_until)
            or a
            sbc hl, de
            jp nc, tp_timed_out
            call wait_if_no_event
            call agi_stopped
            jp nz, tp_timed_out
            call key_enter_esc
            cp $FF
            jp z, tp_tick
tp_timed_out:
            ld a, 1
            ld (tp_result), a
            xor a
            ld (G_VARS + V_WIN_TIME), a
tp_close:
            call text_close_window
            ld a, (tp_result)
            ret

tp_result:  db 0
tp_until:   dw 0

; AGI 1D96h: HL = a message, B = row, C = column, A = width (FFh: the
; middle, 30): formatted and in a box on the screen
window_open_at:
            push bc
            cp $FF
            jp nz, wo_w
            ld a, 30
wo_w:
            or a
            jp nz, wo_w2
            ld a, 30
wo_w2:
            call msg_format
            pop bc
            ld a, (fmt_lines)
            cp 21
            jp c, wo_lines
            ld a, 20
wo_lines:
            ld (win_lines), a
            ld a, (fmt_width)
            ld (win_width), a
            ld a, b                 ; the row: given, or the middle (DS:0D1F)
            cp $FF
            jp nz, wo_row
            ld a, (win_lines)
            ld b, a
            ld a, 19
            sub b
            srl a
            inc a
wo_row:
            ld b, a
            ld a, (pic_row)
            add a, b
            ld (win_row), a
            ld a, c                 ; the column: given, or the middle (DS:0D21)
            cp $FF
            jp nz, wo_col
            ld a, (win_width)
            ld b, a
            ld a, TEXT_COLS
            sub b
            srl a
wo_col:
            ld (win_col), a
            ; AGI 1E4Bh: the box, in 160ths across and rows down from the
            ; picture's top: 10 more than the text each way
            ld a, (win_width)
            add a, a
            add a, a
            add a, 10
            ld (win_w), a
            ld a, (win_lines)
            add a, a
            add a, a
            add a, a
            add a, 10
            ld (win_h), a
            ld a, (win_col)
            add a, a
            add a, a
            sub 5
            ld (win_x), a
            ld a, (pic_row)         ; y = (row + lines - pic_row) * 8 + 4 - h + 1
            ld b, a
            ld a, (win_row)
            sub b
            ld b, a
            ld a, (win_lines)
            add a, b
            add a, a
            add a, a
            add a, a
            add a, 5
            ld b, a
            ld a, (win_h)
            ld c, a
            ld a, b
            sub c
            ld (win_y), a
            ld a, 1
            ld (window_open), a
            ld a, (text_mode)
            or a
            ret nz                  ; (no box on the text screen)
            ; white, a red frame one pixel in (AGI 54C8h)
            ld a, (win_x)
            ld l, a
            ld h, 0
            add hl, hl
            ld (wb_x), hl
            ld a, (win_w)
            ld l, a
            ld h, 0
            add hl, hl
            ld (wb_w), hl
            call win_top
            ld e, a
            ld a, (win_h)
            ld d, a
            ld hl, (wb_x)
            ld bc, (wb_w)
            ld a, C_WHITE
            call fill_rect
            call win_top            ; the bottom line
            ld e, a
            ld a, (win_h)
            add a, e
            sub 2
            ld e, a
            call wb_across
            call win_top            ; the top line
            inc a
            ld e, a
            call wb_across
            call win_top            ; the left side
            add a, 2
            ld e, a
            ld hl, (wb_x)
            inc hl
            inc hl
            call wb_down
            call win_top            ; the right side
            add a, 2
            ld e, a
            ld hl, (wb_x)
            ld bc, (wb_w)
            add hl, bc
            dec hl
            dec hl
            dec hl
            dec hl
            call wb_down
            ; the text: black on white
            ld a, C_BLACK
            ld (tx_fg), a
            ld a, C_WHITE
            ld (tx_bg), a
            ld a, (win_row)
            ld b, a
            ld a, (win_col)
            ld c, a
            ld hl, fmt_buf
wo_text:
            ld a, (hl)
            or a
            jp z, wo_done
            inc hl
            cp 10
            jp nz, wo_char
            inc b
            ld a, (win_col)
            ld c, a
            jp wo_text
wo_char:
            ld e, a
            ld a, b
            cp TEXT_ROWS
            jp nc, wo_next
            ld a, c
            cp TEXT_COLS
            jp nc, wo_next
            push hl
            push bc
            ld a, e
            call text_char
            pop bc
            pop hl
wo_next:
            inc c
            jp wo_text
wo_done:
            jp attr_apply

; the frame: a line across at row E (from 2 in, to 2 before the end)
wb_across:
            ld hl, (wb_w)
            dec hl
            dec hl
            dec hl
            dec hl
            ld b, h
            ld c, l
            ld hl, (wb_x)
            inc hl
            inc hl
            ld d, 1
            ld a, C_RED
            jp fill_rect
; and two dots wide down from row E at column HL (the height less 4)
wb_down:
            ld a, (win_h)
            sub 4
            ld d, a
            ld bc, 2
            ld a, C_RED
            jp fill_rect

; A = the box's top row on Layer 2
win_top:
            ld a, (pic_row)
            add a, a
            add a, a
            add a, a
            add a, AGI_TOP
            ld c, a
            ld a, (win_y)
            add a, c
            ret

; AGI 1F2Bh: the box away (what's under it: the buffer again)
text_close_window:
            ld a, (window_open)
            or a
            ret z
            xor a
            ld (window_open), a
            ld a, (text_mode)
            or a
            ret nz
            ld a, (pic_shown)
            or a
            ret z
            ld a, (win_x)           ; (the box in the buffer's pixels)
            ld b, a
            ld a, (win_y)
            ld c, a
            ld a, (win_w)
            ld d, a
            ld a, (win_h)
            ld e, a
            bit 7, b                ; (a box past the left edge)
            jp z, tcw_x
            add a, b
            ld d, a
            ld a, (win_w)
            add a, b
            ld d, a
            ld b, 0
tcw_x:
            bit 7, c                ; (or above the top)
            jp z, tcw_show
            ld a, e
            add a, c
            ld e, a
            ld c, 0
tcw_show:
            jp show_rect

window_open: db 0
win_row:    db 0
win_col:    db 0
win_lines:  db 0
win_width:  db 0
win_x:      db 0
win_y:      db 0
win_w:      db 0
win_h:      db 0
wb_x:       dw 0
wb_w:       dw 0

; show.pic: text over the picture went with it
text_picture_shown:
            ret

; AGI 2250h: B = row, C = column, HL = a message: written there
text_display:
            push bc
            ld a, TEXT_COLS
            call msg_format
            pop bc
            ld hl, fmt_buf
            jp put_text

; AGI 77E6h: A = an attribute to clear with: A = the colour (in graphics
; mode anything but 0 is white; on the text screen always black)
clear_colour:
            or a
            ret z
            ld a, (text_mode)
            or a
            ld a, C_BLACK
            ret nz
            ld a, C_WHITE
            ret

; AGI 764Dh: B = the top row, C = the bottom, A = the attribute
text_clear_lines:
            ld (cr_args + 4), a
            ld a, b
            ld (cr_args), a
            ld a, c
            ld (cr_args + 2), a
            xor a
            ld (cr_args + 1), a
            ld a, TEXT_COLS - 1
            ld (cr_args + 3), a
            ld hl, cr_args
            jp tcr_from

; clear.text.rect: c_args = top row, left column, bottom row, right
; column, attribute
text_clear_rect:
            ld hl, c_args
tcr_from:
            ld a, (hl)              ; rows past the bottom: not there
            cp TEXT_ROWS
            ret nc
            ld b, a
            inc hl
            ld a, (hl)
            cp TEXT_COLS
            ret nc
            ld c, a
            inc hl
            ld a, (hl)
            cp TEXT_ROWS
            jp c, tcr_r2
            ld a, TEXT_ROWS - 1
tcr_r2:
            sub b
            ret c
            inc a
            add a, a
            add a, a
            add a, a
            ld d, a                 ; the height
            inc hl
            ld a, (hl)
            cp TEXT_COLS
            jp c, tcr_c2
            ld a, TEXT_COLS - 1
tcr_c2:
            sub c
            ret c
            inc a
            push hl
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            ld (tcr_w), hl
            pop hl
            inc hl
            ld a, (hl)
            call clear_colour
            push af
            ld a, b
            add a, a
            add a, a
            add a, a
            add a, AGI_TOP
            ld e, a
            ld l, c
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            ld bc, (tcr_w)
            pop af
            jp fill_rect

cr_args:    ds 5
tcr_w:      dw 0

; text.screen (A = 1) / graphics (A = 0)
text_set_mode:
            push af
            call text_close_window
            pop af
            ld (text_mode), a
            call attr_apply
            ld a, (text_mode)
            or a
            jp z, tsm_graphics
            ld a, (attr_bg)         ; AGI 7829h: all in the background colour
            ld hl, 0
            ld bc, 320
            ld e, AGI_TOP
            ld d, 200
            jp fill_rect
tsm_graphics:
            ld a, C_BLACK           ; AGI 7804h: the picture again, the status and input lines
            ld hl, 0
            ld bc, 320
            ld e, AGI_TOP
            ld d, 200
            call fill_rect
            ld a, (pic_shown)
            or a
            call nz, show_picture
            call text_status_update
            jp text_input_redraw

; AGI 34BDh: the status line, if it's on
text_status_update:
            ld a, (status_on)
            or a
            ret z
            ld a, (status_row)
            ld b, a
            ld c, a
            ld a, $FF
            call text_clear_lines
            xor a                   ; black on white
            ld (tx_fg), a
            ld a, C_WHITE
            ld (tx_bg), a
            ld hl, su_score         ; "Score:%d of %d  " (DS:0F77)
            ld de, su_line
            call str_copy
            ld a, (G_VARS + V_SCORE)
            ex de, hl
            ld c, 0
            call num_text_w
            ex de, hl
            ld de, su_of
            ex de, hl
            call str_copy
            ld a, (G_VARS + V_MAX_SCORE)
            ex de, hl
            ld c, 0
            call num_text_w
            ex de, hl
            ld (hl), ' '
            inc hl
            ld (hl), ' '
            inc hl
            ld (hl), 0
            ld a, (status_row)
            ld b, a
            ld c, 1
            ld hl, su_line
            call put_text
            ld a, (status_row)
            ld b, a
            ld c, 30
            ld hl, su_on
            ld a, (G_FLAGS + F_SOUND)
            or a
            jp nz, su_sound
            ld hl, su_off
su_sound:
            call put_text
            jp attr_apply

; HL = text, DE = where: copied (DE at the 0 after it)
str_copy:
            ld a, (hl)
            ld (de), a
            or a
            ret z
            inc hl
            inc de
            jp str_copy
; HL = text: HL = its 0
str_end:
            ld a, (hl)
            or a
            ret z
            inc hl
            jp str_end

su_score:   db "Score:", 0
su_of:      db " of ", 0
su_on:      db "Sound:on ", 0
su_off:     db "Sound:off", 0
su_line:    ds 24

; AGI 38D7h: the input line: s0 (the prompt), what's typed, the cursor
text_input_redraw:
            ld a, (input_on)
            or a
            ret z
            xor a
            call string_addr        ; s0
            ld de, in_shown
            call str_copy
            ld hl, line_buf
            call str_copy
            ex de, hl
            ld a, (cursor_char)
            or a
            jp nz, tir_cursor
            ld a, ' '
tir_cursor:
            ld (hl), a
            inc hl
            ld (hl), 0
            ld a, (input_row)
            ld b, a
            ld c, a
            xor a
            call text_clear_lines
            ld a, (input_row)
            ld b, a
            ld c, 0
            ld hl, in_shown
            jp put_text

; accept.input (A = 1), prevent.input (A = 0)
text_input_enable:
            or a
            jp nz, text_input_redraw
            ld a, (input_row)
            ld b, a
            ld c, a
            xor a
            jp text_clear_lines

; AGI 3652h: DE = a key on the input line
input_line_key:
            ld a, e
            ld (ilk_key), a
            xor a                   ; the room: 40 - the prompt, less the cursor, at most v24
            call string_addr
            call str_len
            ld b, a
            ld a, TEXT_COLS
            sub b
            ld b, a
            ld a, (cursor_char)
            or a
            jp z, ilk_nocur
            dec b
ilk_nocur:
            ld a, (G_VARS + V_INPUT_LEN)
            cp b
            jp nc, ilk_max
            ld b, a
ilk_max:
            ld a, (ilk_key)
            cp 8
            jp nz, ilk_not_bs
            ld a, (line_len)        ; backspace
            or a
            jp z, text_input_redraw
            dec a
            ld (line_len), a
            ld e, a
            ld d, 0
            ld hl, line_buf
            add hl, de
            ld (hl), 0
            jp text_input_redraw
ilk_not_bs:
            cp 10
            jp z, text_input_redraw
            cp 13
            jp nz, ilk_letter
            ld a, (line_len)        ; Enter
            or a
            jp z, text_input_redraw
            ld hl, line_buf
            ld de, prev_line
            call str_copy
            ld hl, line_buf
            call parse_line
            xor a
            ld (line_len), a
            ld (line_buf), a
            jp text_input_redraw
ilk_letter:
            or a
            jp z, text_input_redraw
            ld a, (line_len)
            cp b
            jp nc, text_input_redraw
            cp TEXT_COLS
            jp nc, text_input_redraw
            ld e, a
            ld d, 0
            ld hl, line_buf
            add hl, de
            ld a, (ilk_key)
            ld (hl), a
            inc hl
            ld (hl), 0
            ld hl, line_len
            inc (hl)
            jp text_input_redraw

ilk_key:    db 0

; HL = text: A = its length
str_len:
            ld b, 0
sl_next:
            ld a, (hl)
            or a
            ld a, b
            ret z
            inc hl
            inc b
            jp sl_next

; AGI 3726h: what's typed rubbed out
input_cancel:
            ld a, (line_len)
            or a
            ret z
            ld de, 8
            call input_line_key
            jp input_cancel

; AGI 3753h: the last line typed back
input_echo:
            ld a, (input_on)
            or a
            ret z
            ld hl, prev_line
            call str_len
            ld b, a
            ld a, (line_len)
            cp b
            ret nc
            ld hl, prev_line
            ld de, line_buf
            call str_copy
            ld a, b
            ld (line_len), a
            jp text_input_redraw

; get.num (AGI 7126h, the line editor at AGI 0DA9h): HL = the prompt, on
; the input line; up to 3 digits. A = the number typed.
text_get_num:
            ld a, TEXT_COLS
            call msg_format
            ld hl, fmt_buf
            ld de, gn_prompt
            call str_copy
            xor a
            ld (gn_len), a
            ld (gn_buf), a
gn_show:
            ld hl, gn_prompt
            ld de, in_shown
            call str_copy
            ld hl, gn_buf
            call str_copy
            ld a, (input_row)
            ld b, a
            ld c, a
            xor a
            call text_clear_lines
            ld a, (input_row)
            ld b, a
            ld c, 0
            ld hl, in_shown
            call put_text
            call dirty_show
gn_key:
            call key_wait_any
            call agi_stopped
            jp nz, gn_esc
            ld a, l
            cp 3
            jp z, gn_clear
            cp $18
            jp z, gn_clear
            cp 8
            jp z, gn_back
            cp 13
            jp z, gn_enter
            cp $1B
            jp z, gn_esc
            ld b, a
            ld a, (gn_len)
            cp 3
            jp nc, gn_show
            ld e, a
            ld d, 0
            ld hl, gn_buf
            add hl, de
            ld (hl), b
            inc hl
            ld (hl), 0
            ld hl, gn_len
            inc (hl)
            jp gn_show
gn_clear:
            xor a
            ld (gn_len), a
            ld (gn_buf), a
            jp gn_show
gn_back:
            ld a, (gn_len)
            or a
            jp z, gn_show
            dec a
            ld (gn_len), a
            ld e, a
            ld d, 0
            ld hl, gn_buf
            add hl, de
            ld (hl), 0
            jp gn_show
gn_esc:
            xor a
            ld (gn_buf), a
gn_enter:
            call text_input_redraw
            ld hl, gn_buf           ; AGI 4DC6h: spaces, then digits
gn_sp:
            ld a, (hl)
            cp ' '
            jp nz, gn_digits
            inc hl
            jp gn_sp
gn_digits:
            jp wf_number

gn_len:     db 0
gn_buf:     ds 4
gn_prompt:  ds 41

; ------------------------------------------------------------------ waiting for keys

; AGI 4482h: the keys waiting, and the event queue, emptied
keys_flush:
            call host_key_ready
            jp z, kf_queue
            call host_key_read
            jp keys_flush
kf_queue:
            xor a
            ld (ev_head), a
            ld (ev_tail), a
            ret

; AGI 45F0h: A = 1 for Enter, 0 for Esc, FFh for anything else (or nothing)
key_enter_esc:
            call event_key
            ld a, h
            or a
            ld a, $FF
            ret nz
            ld a, l
            cp 13
            ld a, 1
            ret z
            ld a, l
            cp $1B
            ld a, 0
            ret z
            ld a, $FF
            ret

; time passes if no event is waiting
wait_if_no_event:
            ld a, (ev_tail)
            ld hl, ev_head
            cp (hl)
            ret nz
            ld a, 1
            jp agi_wait

; AGI 45D7h: HL = the next key
key_wait_any:
            call wait_if_no_event
            call agi_stopped
            ld hl, $1B
            ret nz
            call event_key
            ld a, h
            or l
            jp z, key_wait_any
            ld a, h
            and l
            inc a
            jp z, key_wait_any
            ret

; AGI 4618h: A = 1 for Enter, 0 for Esc
key_wait_enter_esc:
            call keys_flush
kwe_next:
            call wait_if_no_event
            call agi_stopped
            ld a, 0
            ret nz
            call key_enter_esc
            cp $FF
            jp z, kwe_next
            ret

; ------------------------------------------------------------------ the parser (step 5)

; AGI 18ACh: HL = a line typed: its words (not yet: nothing is understood)
parse_line:
            ret

; ------------------------------------------------------------------ the text's state

attr_fg:    db 0                    ; DS:05CD
attr_bg:    db 0                    ; DS:05CF
cursor_char: db 0                   ; DS:05D7
status_on:  db 0                    ; DS:05D9
status_row: db 0                    ; DS:05DB
input_row:  db 0                    ; DS:05D5
pic_row:    db 0                    ; DS:05DD
text_escape: db 0                   ; DS:0D0D
line_len:   db 0                    ; DS:0FF0
line_buf:   ds 41                   ; DS:0F9C: the input line
prev_line:  ds 41                   ; DS:0FC6: for echo.line
in_shown:   ds 100
