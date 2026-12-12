; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; logic.asm: running the game's logic scripts. A port of AGI v2.917's
; logic loader (AGI 117Dh, 119Ah), call (AGI 12AEh), the bytecode runner
; (AGI 293Ch) and the tests (AGI 07E3h, the table at DS:08F5). Remake_SDL3's
; logic.c is the same in C.
;
; A logic stays where it is in RES.BIN: the runner reads its bytecode
; through slot 7 (lg_page, HL), moving on to the next page as it goes. A
; jump turns the place into an offset from the logic's start and back
; (lg_tell, lg_seek). Any command may map something else at slot 7, so
; the runner maps the logic's page again after each.
;
; A logic's messages are coded with "Avis Durgan" (AGI 07ABh): msg_get
; decodes one into msg_buf when it's wanted.

T_LOGIC     EQU 0

; ------------------------------------------------------------------ the logics loaded

; A = a logic's number: IY = its record, or carry if it isn't loaded
lg_find:
            ld iy, G_LOGICS
            ld b, MAX_LOGICS
            ld c, a
            ld a, (lg_count)
            or a
            scf
            ret z
            ld b, a
lf_look:
            ld a, (iy + LG_NUM)
            cp c
            ret z                   ; (no carry)
            ld de, LG_SIZE
            add iy, de
            djnz lf_look
            ld a, c
            scf
            ret

; A = a logic: its record at the end of the list (AGI 119Ah). Carry (and
; agi_fail) if it isn't in RES.BIN or there's no room.
logic_open:
            ld c, a
            ld a, (lg_count)
            cp MAX_LOGICS
            ld b, c
            ld a, E_LOGICS
            jp nc, agi_fail_c
            ld a, c
            ld (lo_num), a
            ld e, T_LOGIC
            call res_find
            ld a, (lo_num)
            ld b, a
            ld a, E_LOGIC
            jp c, agi_fail_c
            ld a, (lg_count)        ; IY: the new record
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld de, G_LOGICS
            add hl, de
            push hl
            pop iy
            ld hl, lg_count
            inc (hl)
            ld a, (lo_num)
            ld (iy + LG_NUM), a
            ld a, (res_page0)
            ld (iy + LG_PAGE), a
            ld hl, (res_ptr0)
            ld (iy + LG_PTR), l
            ld (iy + LG_PTR + 1), h
            ld (iy + LG_SCAN), 2    ; the bytecode starts at 2
            ld (iy + LG_SCAN + 1), 0
            ld (iy + LG_KEPT), 0
            xor a
            ld (iy + LG_NMSGS), a
            ld hl, (res_len)
            ld (iy + LG_END), l
            ld (iy + LG_END + 1), h
            ld (iy + LG_TEXT), l
            ld (iy + LG_TEXT + 1), h
            call res_word           ; the messages: 2 + this
            inc de
            inc de
            ld (lo_msgs), de
            ld hl, (res_len)
            or a
            sbc hl, de
            ret z                   ; (none)
            ret c
            call res_seek
            call res_byte
            ld (iy + LG_NMSGS), a
            ld hl, (lo_msgs)        ; the table of their offsets is after that
            inc hl
            ld (iy + LG_MSGS), l
            ld (iy + LG_MSGS + 1), h
            ld l, a                 ; the coded text starts after the table
            ld h, 0
            inc hl
            add hl, hl
            ld de, (lo_msgs)
            inc de
            add hl, de
            ld (iy + LG_TEXT), l
            ld (iy + LG_TEXT + 1), h
            call res_word           ; and ends at the table's first word (if that's sooner)
            ld hl, (lo_msgs)
            inc hl
            add hl, de
            ex de, hl               ; DE: that, from the logic's start
            ld l, (iy + LG_END)
            ld h, (iy + LG_END + 1)
            or a
            sbc hl, de
            ret c
            ret z
            ld (iy + LG_END), e
            ld (iy + LG_END + 1), d
            or a
            ret

lo_num:     db 0
lo_msgs:    dw 0

; A = a logic: out of the list (AGI 143Ch). The ones after it move up.
logic_unload:
            call lg_find
            ret c
            push iy
            pop de                  ; DE: its record
            ld hl, LG_SIZE
            add hl, de
            push hl                 ; the next
            ld a, (lg_count)
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld bc, G_LOGICS
            add hl, bc              ; the end of the list
            pop bc
            or a
            sbc hl, bc              ; the bytes after it
            ld a, h
            or l
            jp z, lu_done
            push hl
            push bc
            pop hl
            pop bc
            ldir
lu_done:
            ld hl, lg_count
            dec (hl)
            ret

; AGI 10D0h: every logic but logic 0 out
logics_forget:
            ld a, (lg_count)
            or a
            ret z
            ld a, (G_LOGICS + LG_NUM)
            or a
            jp nz, lgf_all
            ld a, 1
            ld (lg_count), a
            ret
lgf_all:
            xor a
            ld (lg_count), a
            ret

; A = a logic: loaded and kept, noted in the script (load.logics, AGI 117Dh)
logic_load:
            ld (ll_num), a
            call logic_load_unrecorded
            ret c
            ld (iy + LG_KEPT), 1
            ld a, (ll_num)
            ld c, a
            xor a                   ; AGI 1190h
            jp script_add

; A = a logic: loaded if it isn't (AGI 119Ah). IY = its record. Carry if it
; can't be.
logic_load_unrecorded:
            ld (ll_num), a
            call lg_find
            ret nc
            call objs_erase_all
            ld a, (ll_num)
            call logic_open
            push af
            push iy
            call objs_draw_all
            pop iy
            pop af
            ret

ll_num:     db 0

; ------------------------------------------------------------------ reading the bytecode

; the next byte (A) at HL in page lg_page, mapped at WINDOW: HL moves on
lg_fetch:
            ld a, (hl)
            inc l
            ret nz
            inc h
            ret nz
            push af                 ; past FFFFh: the next page
            ld a, (lg_page)
            inc a
            ld (lg_page), a
            nextreg $57, a
            pop af
            ld h, WINDOW >> 8
            ret

; DE = an offset in the running logic (IY): HL, lg_page, mapped there
lg_seek:
            ld l, (iy + LG_PTR)
            ld a, (iy + LG_PTR + 1)
            sub WINDOW >> 8
            ld h, a
            add hl, de
            ld a, h
            rlca
            rlca
            rlca
            and 7
            add a, (iy + LG_PAGE)
            ld (lg_page), a
            nextreg $57, a
            ld a, h
            and $1F
            or WINDOW >> 8
            ld h, a
            ret

; HL (in lg_page) as an offset in the running logic (IY): DE
lg_tell:
            ld a, (lg_page)
            sub (iy + LG_PAGE)
            rrca
            rrca
            rrca
            and $E0
            ld d, a
            ld a, h
            and $1F
            or d
            ld d, a
            ld e, l
            ld l, (iy + LG_PTR)
            ld a, (iy + LG_PTR + 1)
            sub WINDOW >> 8
            ld h, a
            ex de, hl
            or a
            sbc hl, de
            ex de, hl
            ret

; jump: HL moves on DE (signed) bytes in the running logic (IY)
lg_jump:
            push de
            call lg_tell
            pop hl
            add hl, de
            ex de, hl
            jp lg_seek

; ------------------------------------------------------------------ running a logic

; A = a logic: run it (AGI 12AEh). Carry if it ended the room (new.room,
; restart, restore) or something failed: the caller stops too.
logic_call:
            ld (lc_num), a
            ld a, (lg_cur)          ; what's running now comes back after
            push af
            ld a, (lg_running)
            push af
            ld hl, (lg_pc)
            push hl
            ld a, (lg_page)
            push af
            ld a, (lc_num)
            call lg_find
            ld a, 0
            jp nc, lc_loaded
            call objs_erase_all     ; not loaded: just for this call
            ld a, (lc_num)
            call logic_open
            jp c, lc_failed
            call objs_draw_all
            ld a, (lc_num)
            call lg_find
            ld a, 1
lc_loaded:
            push af                 ; (1: unload it after)
#ifndef VIEWER
            ld hl, trace_state      ; AGI 12E6h: + waited for a logic call
            ld a, (hl)
            cp 2
            jp nz, lc_traced
            dec (hl)
lc_traced:
            ld a, (lc_num)          ; logic 0: the trace's line of = next
            or a
            jp nz, lc_not_0
            inc a
            ld (trace_sep), a
lc_not_0:
#endif
            ld a, (iy + LG_NUM)
            ld (lg_cur), a
            ld a, 1
            ld (lg_running), a
            ld e, (iy + LG_SCAN)
            ld d, (iy + LG_SCAN + 1)
            call lg_seek
            call lg_run
            pop bc                  ; B: unload it?
            push af                 ; (carry: the room ended)
            ld a, b
            or a
            jp z, lc_kept
            call objs_erase_all
            ld a, (lg_cur)
            call logic_unload
            call objs_draw_all
lc_kept:
            pop bc                  ; (C bit 0: the carry)
            pop af                  ; back to what was running
            ld (lg_page), a
            pop hl
            ld (lg_pc), hl
            pop af
            ld (lg_running), a
            pop af
            ld (lg_cur), a
            push bc
            ld a, (lg_running)
            or a
            jp z, lc_none
            ld a, (lg_cur)
            call lg_find
            ld a, (lg_page)
            nextreg $57, a
lc_none:
            pop bc
            ld a, c
            rra                     ; the carry
            ret
lc_failed:
            pop af
            ld (lg_page), a
            pop hl
            ld (lg_pc), hl
            pop af
            ld (lg_running), a
            pop af
            ld (lg_cur), a
            or a                    ; (no carry; agi_error says)
            ret

lc_num:     db 0

; the bytecode at HL (lg_page; IY its logic) until a return. Carry if a
; command ended the room or something failed.
lg_run:
            call lg_fetch
            or a
            ret z                   ; return
            cp $FE
            jp z, lr_goto
            cp $FF
            jp z, lr_if
            ; an action (AGI 02C4h)
            call cmd_run
            ret c
            ld a, (agi_error)
            or a
            scf
            ret nz
            ld a, (lg_cur)          ; the logic again (a command may have mapped something else)
            call lg_find
            ld a, (lg_page)
            nextreg $57, a
            ld hl, (lg_pc)
            jp lg_run
lr_goto:
            call lg_fetch
            ld e, a
            call lg_fetch
            ld d, a
            call lg_jump
            jp lg_run

            ; if: tests up to the next FFh, then a 2-byte jump over the block
lr_if:
            xor a
            ld (in_or), a
            ld (t_not), a
lr_cond:
            call lg_fetch
            cp $FC
            jp nz, lr_not_or
            ld a, (in_or)
            or a
            jp nz, lr_false         ; an or with nothing true
            inc a
            ld (in_or), a
            jp lr_cond
lr_not_or:
            cp $FF
            jp nz, lr_test
            call lg_fetch           ; all true: run the block
            call lg_fetch
            jp lg_run
lr_test:
            cp $FD
            jp nz, lr_do_test
            ld a, (t_not)
            xor 1
            ld (t_not), a
            jp lr_cond
lr_do_test:
#ifndef VIEWER
            ld (trace_op), a        ; (for the trace window)
            ld (trace_pc), hl
            ld b, a
            ld a, (lg_page)
            ld (trace_page), a
            ld a, b
#endif
            call test_run           ; A = 1 if true
#ifndef VIEWER
            ld b, a                 ; AGI 07FBh: the trace window's line
            ld a, (trace_state)
            dec a
            ld a, b
            call z, trace_test
#endif
            ld b, a
            ld a, (t_not)
            xor b
            ld b, a
            xor a
            ld (t_not), a
            ld a, (agi_error)
            or a
            scf
            ret nz
            ld a, b
            or a
            jp z, lr_untrue
            ld a, (in_or)
            or a
            jp z, lr_cond
            xor a                   ; true in an or: skip to its end
            ld (in_or), a
lr_or_skip:
            call lg_fetch
            cp $FC
            jp z, lr_cond
            jp nc, lr_or_skip
            call skip_test
            jp lr_or_skip
lr_untrue:
            ld a, (in_or)
            or a
            jp nz, lr_cond
lr_false:
            call lg_fetch           ; skip the rest of the tests
            cp $FF
            jp z, lr_jump
            cp $FC
            jp nc, lr_false
            call skip_test
            jp lr_false
lr_jump:
            call lg_fetch           ; then jump over the block
            ld e, a
            call lg_fetch
            ld d, a
            call lg_jump
            jp lg_run

; A = a test: past its arguments
skip_test:
            cp $0E
            jp z, st_said
            ld e, a
            ld d, 0
            push hl
            ld hl, test_argc
            add hl, de
            ld b, (hl)
            pop hl
            inc b
            dec b
            ret z
st_skip:
            call lg_fetch
            djnz st_skip
            ret
st_said:
            call lg_fetch           ; the words: 2 bytes each
            or a
            ret z
            add a, a
            ld b, a
            jp nc, st_skip
            call st_skip            ; (more than 127 words)
            ld b, 0
            jp st_skip

in_or:      db 0
t_not:      db 0

; ------------------------------------------------------------------ the tests (DS:08F5)

; A = a test, its arguments next at HL: A = 1 if it's true. HL past them.
test_run:
            cp $0E
            jp z, t_said
            cp $13
            jp nc, t_bad
            ld (t_num), a
            ld e, a                 ; the arguments into t_args
            ld d, 0
            push hl
            ld hl, test_argc
            add hl, de
            ld b, (hl)
            pop hl
            ld de, t_args
            inc b
            dec b
            jp z, tr_got
tr_arg:
            call lg_fetch
            ld (de), a
            inc de
            djnz tr_arg
tr_got:
            ld (lg_pc), hl
            ld a, (t_num)
            add a, a
            ld e, a
            ld d, 0
            ld hl, t_table
            add hl, de
            ld e, (hl)
            inc hl
            ld d, (hl)
            ex de, hl
            ld de, tr_back
            push de
            jp (hl)
tr_back:
            push af
            ld a, (lg_cur)          ; (have.key may wait: the logic again)
            call lg_find
            ld a, (lg_page)
            nextreg $57, a
            ld hl, (lg_pc)
            pop af
            ret
#ifndef VIEWER
; A = what the test gave: its line in the trace window (keeps A, HL)
trace_test:
            ld (ov_arg), a
            push af
            ld hl, OVD_TEST
            call ov_debug
            pop af
            jp tr_back
#endif
t_bad:
            ld b, a
            ld a, E_TEST
            call agi_fail
            xor a
            ret

t_table:    dw t_false, t_equaln, t_equalv, t_lessn, t_lessv, t_greatern, t_greaterv
            dw t_isset, t_issetv, t_has, t_inroom, t_posn, t_controller, t_havekey
            dw 0, t_strings, t_inbox, t_center, t_right

t_false:
            xor a
            ret
; v[a0] (A) and a1 (B)
t_vn:
            ld a, (t_args + 1)
            ld b, a
            ld a, (t_args)
            ld l, a
            ld h, G_VARS >> 8
            ld a, (hl)
            ret
; v[a0] (A) and v[a1] (B)
t_vv:
            ld a, (t_args + 1)
            ld l, a
            ld h, G_VARS >> 8
            ld b, (hl)
            ld a, (t_args)
            ld l, a
            ld a, (hl)
            ret
t_equaln:
            call t_vn
            jp t_eq
t_equalv:
            call t_vv
t_eq:
            cp b
            jp z, t_true
            xor a
            ret
t_lessn:
            call t_vn
            jp t_lt
t_lessv:
            call t_vv
t_lt:
            cp b
            jp c, t_true
            xor a
            ret
t_greatern:
            call t_vn
            jp t_gt
t_greaterv:
            call t_vv
t_gt:
            cp b
            jp z, t_untrue
            jp nc, t_true
t_untrue:
            xor a
            ret
t_true:
            ld a, 1
            ret
t_isset:
            ld a, (t_args)
t_flag:
            ld l, a
            ld h, G_FLAGS >> 8
            ld a, (hl)
            ret
t_issetv:
            ld a, (t_args)
            ld l, a
            ld h, G_VARS >> 8
            ld a, (hl)
            jp t_flag
t_has:                              ; AGI 08ADh
            ld a, (t_args)
            call item_room
            cp $FF
            jp z, t_true
            xor a
            ret
t_inroom:
            ld a, (t_args + 1)
            ld l, a
            ld h, G_VARS >> 8
            ld b, (hl)
            ld a, (t_args)
            call item_room
            cp b
            jp z, t_true
            xor a
            ret
t_controller:
            ld a, (t_args)
tc_mod:
            cp 50
            jp c, tc_got
            sub 50
            jp tc_mod
tc_got:
            ld l, a
            ld h, 0
            ld de, G_CTRL
            add hl, de
            ld a, (hl)
            ret
t_havekey:                          ; AGI 09BEh
            ld a, (G_VARS + V_KEY)
            or a
            jp nz, t_true
thk_next:
            call event_key
            ld a, h                 ; FFFFh: not a key: the next
            and l
            inc a
            jp z, thk_next
            ld a, l
            or a
            jp nz, thk_key
            ld hl, hk_asked         ; No key. On the PC the keyboard interrupt
            or (hl)                 ; brings keys while a logic loops on
            ld (hl), 1              ; have.key (logic 55's help screens), but
            ret z                   ; here keys come in with the timer's ticks:
            call wait_if_no_event   ; asked again in the same cycle, so a tick
            xor a                   ; goes by
            ret
thk_key:
            ld (G_VARS + V_KEY), a
            jp t_true
hk_asked:   db 0                    ; have.key found nothing this cycle
t_strings:                          ; AGI 0EACh
            ld a, (t_args)
            ld de, cs_a
            call cs_prepare
            ld a, (t_args + 1)
            ld de, cs_b
            call cs_prepare
            ld hl, cs_a
            ld de, cs_b
ts_cmp:
            ld a, (de)
            cp (hl)
            jp nz, t_untrue
            or a
            jp z, t_true
            inc hl
            inc de
            jp ts_cmp

; A = a string: into DE without " \t.,;:'!-", in lower case (AGI 0EF8h)
cs_prepare:
            call string_addr
            ld b, 40
csp_next:
            ld a, (hl)
            or a
            jp z, csp_end
            push hl
            push bc
            ld hl, cs_drop
            ld b, 9
csp_drop:
            cp (hl)
            jp z, csp_dropped
            inc hl
            djnz csp_drop
            cp 'A'
            jp c, csp_put
            cp 'Z' + 1
            jp nc, csp_put
            add a, 32
csp_put:
            ld (de), a
            inc de
csp_dropped:
            pop bc
            pop hl
            inc hl
            djnz csp_next
csp_end:
            xor a
            ld (de), a
            ret

cs_drop:    db " ", 9, ".,;:'!-"
cs_a:       ds 41
cs_b:       ds 41

; the posn family (AGI 08C6h-091Ah): byte compares of the low bytes, as the PC
t_posn:
            call tp_obj
            ld c, b                 ; x1 = x2 = x
            jp tp_box
t_inbox:
            call tp_obj
            ld a, (ix + O_XSIZE)    ; x2 = x + width - 1
            add a, b
            dec a
            ld c, a
            jp tp_box
t_center:
            call tp_obj
            ld a, (ix + O_XSIZE)
            srl a
            add a, b
            ld b, a
            ld c, a
            jp tp_box
t_right:
            call tp_obj
            ld a, (ix + O_XSIZE)
            add a, b
            dec a
            ld b, a
            ld c, a
tp_box:                             ; x1 >= a1, y >= a2, x2 <= a3, y <= a4
            ld a, (t_args + 1)
            ld l, a
            ld a, b
            cp l
            jp c, t_untrue
            ld a, (t_args + 2)
            ld l, a
            ld a, e
            cp l
            jp c, t_untrue
            ld a, (t_args + 3)
            cp c
            jp c, t_untrue
            ld a, (t_args + 4)
            cp e
            jp c, t_untrue
            jp t_true
; IX = object a0, B = its x, E = its y (low bytes)
tp_obj:
            ld a, (t_args)
            call obj_ix
            ld b, (ix + O_X)
            ld e, (ix + O_Y)
            ret

; said (AGI 095Ch): A = 1 if the words typed are these
t_said:
            call lg_fetch
            ld c, a                 ; C: the words to match
            ld a, (n_words)
            ld b, a                 ; B: the words typed left
            ld de, G_WORDS
            or a
            jp z, ts_end
            ld a, (G_FLAGS + F_PARSED)
            or a
            jp nz, ts_end
            ld a, (G_FLAGS + F_INPUT)
            or a
            jp z, ts_end
ts_word:
            ld a, c
            or a
            jp z, ts_end
            dec c
            call lg_fetch           ; the word (9999 = "rol": the rest)
            ld (ts_w), a
            call lg_fetch
            ld (ts_w + 1), a
            push hl
            ld hl, (ts_w)
            push de
            ld de, 9999
            or a
            sbc hl, de
            pop de
            pop hl
            jp z, ts_rol
            ld a, b
            or a
            jp nz, ts_have
            inc b                   ; more to match than typed
            jp ts_end
ts_have:
            push hl
            ld hl, (ts_w)
            ld a, (de)
            cp l
            jp nz, ts_any
            inc de
            ld a, (de)
            dec de
            cp h
            jp z, ts_match
ts_any:
            ld a, h                 ; word 1 matches any
            or a
            jp nz, ts_nomatch
            ld a, l
            cp 1
            jp nz, ts_nomatch
ts_match:
            pop hl
            inc de
            inc de
            dec b
            jp ts_word
ts_nomatch:
            pop hl
            jp ts_end
ts_rol:
            call ts_skip_c          ; "rol": the rest of what was typed matches
            ld bc, 0
ts_end:
            ld a, b
            or c
            jp nz, ts_no
            ld a, 1
            ld (G_FLAGS + F_PARSED), a
            ld (lg_pc), hl
            ret
ts_no:
            call ts_skip_c
            ld (lg_pc), hl
            xor a
            ret

; past the C words left
ts_skip_c:
            ld a, c
            or a
            ret z
ts_skip:
            call lg_fetch
            call lg_fetch
            dec c
            jp nz, ts_skip
            ret

ts_w:       dw 0

t_num:      db 0
t_args:     ds 8

; A = an inventory item: A = its room
item_room:
            push hl
            ld hl, agi_nitems
            cp (hl)
            jp c, ir_ok
            ld b, a
            ld a, E_ITEM
            call agi_fail
            xor a
ir_ok:
            ld l, a
            ld h, 0
            push de
            ld de, G_ITEMS
            add hl, de
            pop de
            ld a, (hl)
            pop hl
            ret

; A = a string: HL = it (out of range: agi_fail, s0)
string_addr:
            cp 24
            jp c, sa_ok
            ld b, a
            ld a, E_STRING
            call agi_fail
            xor a
sa_ok:
            ld l, a                 ; * 40
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            push de
            ld d, h
            ld e, l
            add hl, hl
            add hl, hl
            add hl, de
            ld de, G_STRINGS
            add hl, de
            pop de
            ret

; ------------------------------------------------------------------ messages

; A = a message of the running logic: HL = it in msg_buf ("" if there's none)
msg_get:
            ld c, a
            ld a, (lg_cur)
            push bc
            call lg_find
            pop bc
            jp nc, msg_of
            ld hl, (msg_dst)
            ld (hl), 0
            ret

; C = a message of logic IY: HL = it in msg_buf ("" if there's none).
; lg_page is kept: the running logic carries on from it after the command.
msg_of:
            ld a, (lg_page)
            push af
            call mo_read
            pop af
            ld (lg_page), a
            ret
mo_read:
            ld hl, (msg_dst)
            ld (hl), 0
            ld a, c
            or a
            jp z, mo_none
            ld a, (iy + LG_NMSGS)
            cp c
            jp c, mo_none
            ld l, c                 ; its offset: the table + 2 * n
            ld h, 0
            add hl, hl
            ld e, (iy + LG_MSGS)
            ld d, (iy + LG_MSGS + 1)
            add hl, de
            ex de, hl
            push de
            call lg_seek
            call lg_fetch
            ld e, a
            call lg_fetch
            ld d, a
            pop hl                  ; (offsets count from the table)
            ld a, d
            or e
            jp z, mo_none
            ld l, (iy + LG_MSGS)
            ld h, (iy + LG_MSGS + 1)
            add hl, de
            ex de, hl               ; DE: the message, from the logic's start
            push de
            ld l, (iy + LG_TEXT)    ; the key's place: (DE - text) mod 11
            ld h, (iy + LG_TEXT + 1)
            ex de, hl
            or a
            sbc hl, de
            ld c, 11
            call div16_8
            ld (mo_key), a
            pop de
            ld l, (iy + LG_END)     ; the coded bytes left: end - DE
            ld h, (iy + LG_END + 1)
            or a
            sbc hl, de
            jp nc, mo_left
            ld hl, 0
mo_left:
            ld (mo_coded), hl
            call lg_seek
            ld de, (msg_dst)
            ld b, 0                 ; (at most 511 letters)
            ld c, 2
mo_byte:
            call lg_fetch
            push hl
            ld hl, (mo_coded)
            push af
            ld a, h
            or l
            jp z, mo_plain
            dec hl
            ld (mo_coded), hl
            ld a, (mo_key)
            ld l, a
            ld h, 0
            push de
            ld de, avis
            add hl, de
            pop de
            pop af
            xor (hl)
            push af
            ld a, (mo_key)
            inc a
            cp 11
            jp c, mo_key_ok
            xor a
mo_key_ok:
            ld (mo_key), a
mo_plain:
            pop af
            pop hl
            ld (de), a
            or a
            jp z, mo_none
            inc de
            djnz mo_byte
            dec c
            jp nz, mo_byte
            xor a
            dec de
            ld (de), a
mo_none:
            ld hl, (msg_dst)
            ret

msg_dst:    dw msg_buf              ; where msg_get puts a message

mo_key:     db 0
mo_coded:   dw 0

; ------------------------------------------------------------------ the logic's state

lg_count:   db 0                    ; how many are loaded (G_LOGICS)
lg_cur:     db 0                    ; the one running
lg_running: db 0                    ; 1 while one is
lg_page:    db 0                    ; the page its bytecode is being read from
lg_pc:      dw 0                    ; and where (at WINDOW), between commands
n_words:    db 0                    ; DS:0C9B: the words of the last line typed
test_argc:  ds 19                   ; DS:08F5 + 2: each test's arguments
