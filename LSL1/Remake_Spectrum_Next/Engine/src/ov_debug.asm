; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; ov_debug.asm: an overlay (ovl.asm) for Sierra's trace window, the
; debugging aid on the PC's Scroll Lock key (here: Caps Shift + 2, the
; Next's Caps Lock key). A port of AGI 8BCAh-8FCFh.
;
; With the game's debug mode on (flag 10), the key opens a box over the
; picture. Each command the logics run then shows in it, one line each,
; and the game waits for a key: "logic: name(arguments)", a second line
; with the variables' values for commands that take variables, and " :T"
; or " :F" for a test's result. + runs on to the next logic call. The
; names are messages of the logic trace.info named (LSL1: logic 53;
; actions are message n, tests message 220 + n, and LSL1's test names are
; one out, so greatern shows as greaterv: the PC shows them so too). The
; key again closes the box. Original_IBM/docs/debug-mode.md has more.

#include "defs.asm"
#include "data.asm"
#include "ovl.asm"
#include "../build/labels.asm"

            org $0000
            ds 16                   ; (0008h is esxDOS's RST: no code there)
            jp d_toggle             ; 0010h
            jp d_on                 ; 0013h
            jp d_action             ; 0016h
            jp d_test               ; 0019h

TR_LEFT     EQU 2                   ; DS:1D0C: the text's first column
TR_RIGHT    EQU TR_LEFT + 35        ; DS:1D10: and its last
TR_X        EQU TR_LEFT * 4 - 5     ; the box: 160ths across (AGI 8C39h)
TR_W        EQU $9A                 ; and its width

; ------------------------------------------------------------------ opening and closing

; the key went down (AGI 59E4h): open the box, or close it
d_toggle:
            ld a, (trace_state)
            or a
            jp nz, d_close
; trace.on (AGI 8BCAh) and the key: the box up, if debug mode is on (AGI 8BE7h)
d_on:
            ld a, (trace_state)
            or a
            ret nz
            ld a, (G_FLAGS + 10)
            or a
            ret z
            inc a
            ld (trace_state), a
            ld a, (pic_row)         ; the rows: DS:05DD + top + 1 ...
            ld b, a
            ld a, (trace_top)
            add a, b
            inc a
            ld (tr_top), a
            ld b, a
            ld a, (trace_height)    ; ... to that + height - 1
            add a, b
            dec a
            ld (tr_bot), a
            add a, a                ; the box's bottom: that row * 8 + 5, taken
            add a, a                ; from the picture's top as a box's y is
            add a, a                ; (so it sits a row lower than its text)
            add a, 5 + 1
            ld b, a
            ld a, (trace_height)    ; its height: height * 8 + 10
            add a, a
            add a, a
            add a, a
            add a, 10
            ld (tr_h), a
            ld c, a
            ld a, b
            sub c
            ld (tr_y), a
            ld hl, (win_x)          ; (a message box may be up: its place kept)
            push hl
            ld hl, (win_w)
            push hl
            ld (win_y), a
            ld a, TR_X
            ld (win_x), a
            ld a, TR_W
            ld (win_w), a
            ld a, (tr_h)
            ld (win_h), a
            ld a, C_RED             ; AGI 54C8h(box, 040Fh): white, a red frame
            call win_box
            pop hl
            ld (win_w), hl
            pop hl
            ld (win_x), hl
            or a
            ret

; AGI 8CB2h: the box away, the picture back under it (5544h)
d_close:
            xor a
            ld (trace_state), a
            ld a, (text_mode)
            or a
            ret nz
            ld b, TR_X
            ld a, (tr_y)
            ld c, a
            ld d, TR_W
            ld a, (tr_h)
            ld e, a
            call show_rect
            or a
            ret

; ------------------------------------------------------------------ a line for each command

; an action, before it runs (AGI 02DAh, 8CDCh): c_op, c_args
d_action:
            ld a, (c_op)
            ld (tl_op), a
            xor a
            ld (tl_test), a
            ld hl, $061D            ; AGIDATA's table of actions
            jp tl_go

; a test, after it (AGI 07FBh, 8D02h): A = what it gave, trace_op its
; number, trace_pc and trace_page where its arguments are in the logic
d_test:
            ld a, (ov_arg)
            ld (tl_result), a
            ld a, (trace_op)
            ld (tl_op), a
            ld a, 1
            ld (tl_test), a
            ld hl, $08F5            ; AGIDATA's table of tests
tl_go:                              ; AGI 8D44h
            ld a, (tl_op)           ; the command's entry: 4 bytes, the third its
            ld e, a                 ; arguments, the fourth which are variables
            ld d, 0
            ex de, hl
            add hl, hl
            add hl, hl
            add hl, de
            ld de, WINDOW + 2
            add hl, de
            ld a, (ds_page)
            nextreg $57, a
            ld a, (hl)
            ld (tl_argc), a
            inc hl
            ld a, (hl)
            ld (tl_mask), a
            call tl_args            ; (into tl_buf while the logic's at hand)
            ld a, (tx_fg)           ; AGI 78C2h, 770Eh: black on white
            ld (tl_fg), a
            ld a, (tx_bg)
            ld (tl_bg), a
            ld a, C_BLACK
            ld (tx_fg), a
            ld a, C_WHITE
            ld (tx_bg), a
            call tr_scroll
            ld a, (trace_sep)       ; logic 0 came round again: a line of =
            or a
            jp z, tl_no_sep
            xor a
            ld (trace_sep), a
            ld hl, tr_sep           ; DS:1CC2
            call tr_puts
            call tr_scroll
tl_no_sep:
            ld a, (lg_cur)          ; "%d: %s" (DS:1CE4)
            call tr_num
            ld a, ':'
            call tr_putc
            ld a, ' '
            call tr_putc
            ld a, (trace_logic)     ; the names: a logic's messages
            or a
            jp z, tl_no_names
            call lg_find
            jp c, tl_no_names
            ld a, (tl_test)         ; actions: message n, tests: 220 + n
            or a
            jp z, tl_msg
            ld a, 220
tl_msg:
            ld b, a
            ld a, (tl_op)
            or a
            ld hl, tr_return        ; (0: "return", DS:1CEB; never on a
            jp z, tl_name           ; line here, as 0 isn't traced)
            add a, b
            ld c, a
            call msg_of
tl_name:
            call tr_puts
            jp tl_list
tl_no_names:
            ld a, (tl_op)           ; "%d: %d" (DS:1CDD)
            call tr_num
tl_list:                            ; AGI 8E62h: "(1,2,3)"
            ld a, (tr_col)
            ld (tl_col), a
            ld c, 0
            call tl_print
            ld a, (tl_mask)         ; any variables: their values under
            or a
            jp z, tl_result_tf
            call tr_scroll
            ld a, (tl_col)
            ld (tr_col), a
            ld a, (tl_mask)
            ld c, a
            call tl_print
tl_result_tf:
            ld a, (tl_test)         ; a test: " :T" or " :F" at the right
            or a
            jp z, tl_wait
            ld a, TR_RIGHT - 2
            ld (tr_col), a
            ld a, ' '
            call tr_putc
            ld a, ':'
            call tr_putc
            ld a, (tl_result)
            or a
            ld a, 'F'
            jp z, tl_tf
            ld a, 'T'
tl_tf:
            call tr_putc
tl_wait:                            ; AGI 8E24h: a key (or the box closed)
            ld a, (trace_state)
            or a
            jp z, tl_closed
            call wait_if_no_event
            call agi_stopped        ; (the Next's own: quitting)
            jp nz, tl_done
            call event_get
            ld (tl_ev), hl
            jp nz, tl_got
            ld hl, 0
            ld (tl_ev), hl
            jp tl_wait
tl_got:
            ld a, (hl)
            cp EV_KEY
            jp nz, tl_wait
tl_plus:
            inc hl
            ld a, (hl)
            inc hl
            cp '+'                  ; +: on to the next logic call
            jp nz, tl_done
            ld a, (hl)
            or a
            jp nz, tl_done
            ld a, 2
            ld (trace_state), a
            jp tl_done
; the key closed the box while it waited: the PC still looks at the last
; event it read for a + (AGI 8E3Fh), though the queue may have put a new
; event in its place since (a '+' there: tracing goes on, with no box)
tl_closed:
            ld hl, (tl_ev)
            ld a, h
            or l
            jp nz, tl_plus
tl_done:
            ld a, (tl_fg)           ; AGI 78FCh
            ld (tx_fg), a
            ld a, (tl_bg)
            ld (tx_bg), a
            or a
            ret

; C = which are variables (80h the first): "(" the arguments ")", a
; variable's value where its bit is set
tl_print:
            push bc
            ld a, '('
            call tr_putc
            pop bc
            ld a, (tl_n)
            or a
            jp z, tp_end
            ld b, a
            ld hl, tl_buf
tp_next:
            sla c                   ; this one's bit (80h first)
            push bc
            ld e, (hl)
            inc hl
            ld d, (hl)
            inc hl
            push hl
            ex de, hl
            jp nc, tp_raw
            ld h, G_VARS >> 8       ; (H = 69h, L = the variable)
            ld l, (hl)
            ld h, 0
tp_raw:
            call tr_num16
            pop hl
            pop bc
            djnz tp_comma
            jp tp_end
tp_comma:
            ld a, ','
            push hl
            push bc
            call tr_putc
            pop bc
            pop hl
            jp tp_next
tp_end:
            ld a, ')'
            jp tr_putc

; the arguments into tl_buf (2 bytes each) and tl_n how many: said's
; words from the logic (AGI 8D17h: test 0Eh's are words, the count first)
tl_args:
            ld a, (tl_test)
            or a
            ld hl, c_args
            jp z, ta_bytes
            ld a, (tl_op)
            cp $0E
            ld hl, t_args
            jp nz, ta_bytes
            ld a, (lg_page)         ; said: read it again from the logic
            push af
            ld a, (trace_page)
            ld (lg_page), a
            nextreg $57, a
            ld hl, (trace_pc)
            call lg_fetch
            cp 16                   ; (tl_buf holds 16)
            jp c, ta_n
            ld a, 16
ta_n:
            ld (tl_n), a
            ld de, tl_buf
            or a
            jp z, ta_said_end
            ld b, a
ta_word:
            call lg_fetch
            ld (de), a
            inc de
            call lg_fetch
            ld (de), a
            inc de
            djnz ta_word
ta_said_end:
            pop af
            ld (lg_page), a
            ret
ta_bytes:
            ld a, (tl_argc)
            ld (tl_n), a
            or a
            ret z
            ld b, a
            ld de, tl_buf
ta_byte:
            ld a, (hl)
            inc hl
            ld (de), a
            inc de
            xor a
            ld (de), a
            inc de
            djnz ta_byte
            ret

; ------------------------------------------------------------------ the window's text

; AGI 8FADh: the rows up one (int 10h AH=06h over the window, attribute
; FFh: white), the place to write at the bottom row's left
tr_scroll:
            ld a, TR_LEFT
            ld (tr_col), a
            ld a, (tr_top)
            add a, a
            add a, a
            add a, a
            add a, AGI_TOP
            ld (ts_y), a
            ld a, (tr_bot)
            ld b, a
            ld a, (tr_top)
            ld c, a
            ld a, b
            sub c                   ; (rows - 1) * 8 move up
            add a, a
            add a, a
            add a, a
            ld (ts_len), a
            ld hl, TR_LEFT * 8
ts_column:
            push hl
            call l2_column          ; A: the column's high byte (slot 7)
            ld d, a
            ld h, a
            ld a, (ts_y)
            ld e, a
            add a, 8
            ld l, a
            ld a, (ts_len)
            or a
            jp z, ts_fill
            ld c, a
            ld b, 0
            ldir
ts_fill:
            ex de, hl
            ld b, 8
            ld a, C_WHITE
ts_white:
            ld (hl), a
            inc l
            djnz ts_white
            pop hl
            inc hl
            ld de, (TR_RIGHT + 1) * 8
            ld a, l
            cp e
            jp nz, ts_column
            ld a, h
            cp d
            jp nz, ts_column
            ret

; the text at HL (0 ends it) on the bottom row from tr_col
tr_puts:
            ld a, (hl)
            or a
            ret z
            inc hl
            push hl
            call tr_putc
            pop hl
            jp tr_puts

; A = a letter at the bottom row, column tr_col (moves on; none past 40)
tr_putc:
            ld e, a
            ld a, (tr_col)
            cp 40
            ret nc
            ld c, a
            inc a
            ld (tr_col), a
            ld a, (tr_bot)
            cp 25
            ret nc
            ld b, a
            ld a, e
            jp text_char

; A (or HL) as "%d"
tr_num:
            ld l, a
            ld h, 0
tr_num16:
            ld b, 0                 ; the digits, last first, on the stack
tn_div:
            push bc
            ld c, 10
            call div16_8
            pop bc
            push af
            inc b
            ld a, h
            or l
            jp nz, tn_div
tn_digit:
            pop af
            add a, '0'
            push bc
            call tr_putc
            pop bc
            djnz tn_digit
            ret

tr_sep:     db "==========================", 0     ; DS:1CC2
tr_return:  db "return", 0                          ; DS:1CEB

tr_top:     db 0                    ; DS:1D0A: the first row of text
tr_bot:     db 0                    ; DS:1D0E: the last
tr_y:       db 0                    ; the box: y from the picture's top
tr_h:       db 0                    ; and its height
tr_col:     db 0                    ; where the next letter goes
ts_y:       db 0
ts_len:     db 0
tl_op:      db 0
tl_test:    db 0
tl_result:  db 0
tl_argc:    db 0
tl_mask:    db 0
tl_n:       db 0
tl_col:     db 0                    ; the column after the name (AGI 8E6Ah)
tl_fg:      db 0
tl_bg:      db 0
tl_ev:      dw 0                    ; the last event read (AGI 8E2Eh)
tl_buf:     ds 32
