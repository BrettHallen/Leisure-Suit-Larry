; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; objs.asm: the animated objects ("screen objects"). A port of AGI
; v2.917's code that sets views, loops and cels, moves objects, checks where
; they may stand, and draws them into the screen buffer with what was under
; them saved. Remake_SDL3's objs.c is the same in C and names each
; original routine (AGI xxxxh).
;
; Object routines take the object in IX and keep it there.
;
; Drawn objects are in two lists (AGI 0358h): the ones that update each
; cycle and the ones that don't. Each entry keeps where the background
; under the object was saved: in one of four pages (BLIT_PAGE1-4), taken
; in turn like a stack, since lists are always put back (erased) in the
; reverse of the order they were drawn.

; ------------------------------------------------------------------ views

; A = a view: loaded (AGI 3979h). Carry if it isn't in RES.BIN.
view_load:
            ld (vl_num), a
            ld hl, G_VIEW_IN
            call bit_of
            ret nz                  ; (no carry)
            ld a, (vl_num)          ; AGI 3A1Eh
            ld c, a
            ld a, 1
            call script_add
            ld a, (vl_num)
            ld e, T_VIEW
            call res_find
            jp c, vl_missing
            call objs_erase_all
            ld a, (vl_num)
            ld hl, G_VIEW_IN
            call bit_of
            ld a, b
            or (hl)
            ld (hl), a
            call objs_draw_all
            or a
            ret
vl_missing:
            ld a, (vl_num)
            ld b, a
            ld a, E_VIEW
            jp agi_fail_c

; A = a view: out (AGI 3F0Dh)
view_discard:
            ld (vl_num), a
            ld hl, G_VIEW_IN
            call bit_of
            jp z, vl_missing        ; (error 1: not loaded)
            ld a, (vl_num)          ; AGI 3F35h
            ld c, a
            ld a, 7
            call script_add
            call objs_erase_all
            ld a, (vl_num)
            ld hl, G_VIEW_IN
            call bit_of
            ld a, b
            cpl
            and (hl)
            ld (hl), a
            jp objs_draw_all

vl_num:     db 0

; ------------------------------------------------------------------ view, loop, cel

; AGI 3AE7h: A = the view for object IX
obj_set_view:
            ld (sv_num), a
            ld hl, G_VIEW_IN
            call bit_of
            ld a, (sv_num)
            jp z, vl_missing_a      ; (error 3: not loaded)
            ld (ix + O_VIEW), a
            inc a
            ld (ix + O_VIEW_OFS), a
            ld (ix + O_VIEW_OFS + 1), 0
            dec a
            call view_open
            ld a, (view_loops)
            ld (ix + O_LOOPS), a
            ld b, a
            ld a, (ix + O_LOOP)
            cp b
            jp c, osv_loop
            xor a
osv_loop:
            jp obj_set_loop
vl_missing_a:
            ld (vl_num), a
            jp vl_missing

sv_num:     db 0

; AGI 3BB7h: A = the loop for object IX
obj_set_loop:
            ld c, a
            ld a, (ix + O_VIEW_OFS)
            or (ix + O_VIEW_OFS + 1)
            jp z, osl_bad
            ld a, c
            cp (ix + O_LOOPS)
            jp nc, osl_bad
            ; AGI 3C1Bh: point at it; the cel goes back to 0 if it isn't there
            ld (ix + O_LOOP), a
            push af
            ld a, (ix + O_VIEW)
            call view_open
            pop af
            call loop_open
            ld hl, (vw_loop_ofs)
            ld (ix + O_LOOP_OFS), l
            ld (ix + O_LOOP_OFS + 1), h
            ld a, (cel_count)
            ld (ix + O_CELS), a
            ld b, a
            ld a, (ix + O_CEL)
            cp b
            jp c, osl_cel
            xor a
            ld (ix + O_CEL), a
osl_cel:
            jp obj_set_cel
osl_bad:
            ld b, c
            ld a, E_LOOP
            jp agi_fail

; AGI 3CCBh: A = the cel for object IX (its size, kept in the picture)
obj_set_cel:
            ld c, a
            ld a, (ix + O_VIEW_OFS)
            or (ix + O_VIEW_OFS + 1)
            jp z, osc_bad
            ld a, c
            cp (ix + O_CELS)
            jp nc, osc_bad
            ; AGI 3D6Ah: point at it, take its size
            ld (ix + O_CEL), a
            call obj_cel_find
            ld (ix + O_CEL_OFS), e
            ld (ix + O_CEL_OFS + 1), d
            call res_seek
            call cel_head
            ld a, (cel_w)
            ld (ix + O_XSIZE), a
            ld (ix + O_XSIZE + 1), 0
            ld a, (cel_h)
            ld (ix + O_YSIZE), a
            ld (ix + O_YSIZE + 1), 0
            ; x + width past the right edge: moved back
            ld l, (ix + O_X)
            ld h, (ix + O_X + 1)
            ld e, (ix + O_XSIZE)
            ld d, 0
            add hl, de
            ld de, PIC_W + 1
            call cmp_signed         ; (x + w > 160)?
            jp c, osc_y
            set 2, (ix + O_FLAGS + 1)
            ld hl, PIC_W
            ld e, (ix + O_XSIZE)
            ld d, 0
            or a
            sbc hl, de
            ld (ix + O_X), l
            ld (ix + O_X + 1), h
osc_y:
            ; y - height < -1: moved down (not above the horizon)
            ld l, (ix + O_Y)
            ld h, (ix + O_Y + 1)
            ld e, (ix + O_YSIZE)
            ld d, 0
            or a
            sbc hl, de
            ld de, -1
            call cmp_signed
            ret nc
            set 2, (ix + O_FLAGS + 1)
            ld a, (ix + O_YSIZE)
            dec a
            ld (ix + O_Y), a
            ld (ix + O_Y + 1), 0
            ld b, a
            ld a, (horizon)
            cp b
            ret c                   ; y > horizon
            bit 3, (ix + O_FLAGS)
            ret nz
            inc a
            ld (ix + O_Y), a
            ret
osc_bad:
            ld b, c
            ld a, E_CEL
            jp agi_fail

; carry if HL < DE (signed). Keeps HL, DE.
cmp_signed:
            push hl
            ld a, h
            xor d
            jp m, cs_diff
            or a
            sbc hl, de
            pop hl
            ret
cs_diff:
            ld a, h                 ; different signs: HL < DE if HL is negative
            rla
            pop hl
            ret

; object IX's view, loop and cel: DE = the cel's offset in the view (from
; the loop's), with the view found (res_find) and vw_loop its loop
obj_cel_find:
            ld a, (ix + O_VIEW)
            call view_open
            ld a, (ix + O_LOOP)
            ld (vw_loop), a
            ld l, (ix + O_LOOP_OFS)
            ld h, (ix + O_LOOP_OFS + 1)
            ld (vw_loop_ofs), hl
            ld a, (ix + O_CEL)
            add a, a
            ld e, a
            ld d, 0
            add hl, de
            inc hl
            ex de, hl
            call res_seek
            call res_word
            ld hl, (vw_loop_ofs)
            add hl, de
            ex de, hl
            ret

; object IX's cel: opened for drawing (cel_w, cel_h, cel_key, cel_flip,
; and the reading at its rows)
obj_cel_open:
            ld a, (ix + O_VIEW)
            call view_open
            ld a, (ix + O_LOOP)
            ld (vw_loop), a
            ld e, (ix + O_CEL_OFS)
            ld d, (ix + O_CEL_OFS + 1)
            call res_seek
            jp cel_head

; ------------------------------------------------------------------ where an object may be

; AGI 594Ch: inside the picture and below the horizon? Z if so.
pos_ok:
            bit 7, (ix + O_X + 1)   ; x >= 0
            ret nz
            ld l, (ix + O_X)
            ld h, (ix + O_X + 1)
            ld e, (ix + O_XSIZE)
            ld d, (ix + O_XSIZE + 1)
            add hl, de
            ld de, PIC_W + 1        ; x + w <= 160
            call cmp_signed
            jp nc, po_no
            ld l, (ix + O_Y)
            ld h, (ix + O_Y + 1)
            ld e, (ix + O_YSIZE)
            ld d, (ix + O_YSIZE + 1)
            or a
            sbc hl, de
            ld de, -1               ; y - h >= -1
            call cmp_signed
            jp c, po_no
            ld l, (ix + O_Y)
            ld h, (ix + O_Y + 1)
            ld de, PIC_H            ; y <= 167
            call cmp_signed
            jp nc, po_no
            bit 3, (ix + O_FLAGS)   ; below the horizon (unless it ignores it)
            jp nz, po_yes
            ld a, (horizon)         ; HL = y
            ld e, a
            ld d, 0
            inc de
            call cmp_signed         ; y < horizon + 1: above it
            jp c, po_no
po_yes:
            xor a
            ret
po_no:
            or 1
            ret

; AGI 4719h: NZ if it bumps into another object
collides:
            bit 1, (ix + O_FLAGS + 1)   ; OH_IGN_OBJS
            jp nz, co_none
            ld iy, G_OBJS
            ld a, (agi_nobjs)
            ld b, a
co_next:
            ld a, (iy + O_FLAGS)
            and OF_ANIMATED | OF_DRAWN
            cp OF_ANIMATED | OF_DRAWN
            jp nz, co_skip
            bit 1, (iy + O_FLAGS + 1)
            jp nz, co_skip
            ld a, (ix + O_NUM)
            cp (iy + O_NUM)
            jp z, co_skip
            ; o.x + o.w < d.x: apart
            ld l, (ix + O_X)
            ld h, (ix + O_X + 1)
            ld e, (ix + O_XSIZE)
            ld d, (ix + O_XSIZE + 1)
            add hl, de
            ld e, (iy + O_X)
            ld d, (iy + O_X + 1)
            call cmp_signed
            jp c, co_skip
            ; o.x > d.x + d.w: apart
            ld l, (iy + O_X)
            ld h, (iy + O_X + 1)
            ld e, (iy + O_XSIZE)
            ld d, (iy + O_XSIZE + 1)
            add hl, de
            ld e, (ix + O_X)
            ld d, (ix + O_X + 1)
            call cmp_signed
            jp c, co_skip
            ld l, (ix + O_Y)
            ld h, (ix + O_Y + 1)
            ld e, (iy + O_Y)
            ld d, (iy + O_Y + 1)
            or a
            sbc hl, de
            jp z, co_hit            ; on the same line
            add hl, de
            call cmp_signed
            jp c, co_above
            ; below it now: crossed if it was above
            ld l, (ix + O_PREV_Y)
            ld h, (ix + O_PREV_Y + 1)
            ld e, (iy + O_PREV_Y)
            ld d, (iy + O_PREV_Y + 1)
            call cmp_signed
            jp c, co_hit
            jp co_skip
co_above:
            ld l, (iy + O_PREV_Y)   ; above it now: crossed if it was below
            ld h, (iy + O_PREV_Y + 1)
            ld e, (ix + O_PREV_Y)
            ld d, (ix + O_PREV_Y + 1)
            call cmp_signed
            jp c, co_hit
co_skip:
            ld de, OBJ_SIZE
            add iy, de
            dec b
            jp nz, co_next
co_none:
            xor a
            ret
co_hit:
            or 1
            ret

; AGI 55F0h: may object IX stand here? Z if so. Looks at the priority under
; its bottom row. Sets f0 (all water) and f3 (a trigger) for ego.
can_be_here:
            bit 2, (ix + O_FLAGS)   ; (a fixed priority stays)
            jp nz, cb_pri
            ld a, (ix + O_Y)
            call priority_of_row
            ld (ix + O_PRIORITY), a
cb_pri:
            xor a
            ld (cb_bad), a
            ld (cb_trigger), a
            inc a
            ld (cb_water), a
            ld a, (ix + O_PRIORITY)
            cp 15
            jp nz, cb_look
            xor a                   ; priority 15: anywhere (and not water)
            ld (cb_water), a
            jp cb_ego
cb_look:
            ld b, (ix + O_X)
            ld c, (ix + O_Y)
            call buf_addr
            ld b, (ix + O_XSIZE)
cb_px:
            ld a, (hl)
            and $F0
            jp z, cb_no             ; priority 0: a wall
            cp $30
            jp z, cb_px_next        ; water
            ld e, a
            xor a
            ld (cb_water), a
            ld a, e
            cp $10
            jp nz, cb_trig
            bit 1, (ix + O_FLAGS)   ; a block, unless it ignores them
            jp z, cb_no
cb_trig:
            cp $20
            jp nz, cb_px_next
            ld a, 1
            ld (cb_trigger), a
cb_px_next:
            inc hl
            djnz cb_px
            ld a, (cb_water)        ; all water: not for land only; else not for water only
            or a
            jp z, cb_land
            bit 3, (ix + O_FLAGS + 1)
            jp nz, cb_no_flags
            jp cb_ego
cb_land:
            bit 0, (ix + O_FLAGS + 1)
            jp z, cb_ego
cb_no_flags:
            ld a, 1
            ld (cb_bad), a
            jp cb_ego
cb_no:
            ld a, 1
            ld (cb_bad), a
cb_ego:
            ld a, (ix + O_NUM)
            or a
            jp nz, cb_done
            ld a, (cb_trigger)
            ld (G_FLAGS + F_EGO_TOUCH), a
            ld a, (cb_water)
            ld (G_FLAGS + F_EGO_WATER), a
cb_done:
            ld a, (cb_bad)
            or a
            ret

cb_bad:     db 0
cb_water:   db 0
cb_trigger: db 0

; A = a row (0-167): A = its priority (DS:1270, AGI 55DAh): rows 0-47
; are 4, then 12 rows each for 5-14. (A row past 167 wraps, as the PC's.)
priority_of_row:
            cp PIC_H
            jp c, pr_in
            sub PIC_H
pr_in:
            cp 48
            jp nc, pr_band
            ld a, 4
            ret
pr_band:
            sub 48
            ld b, 5
pr_sub:
            cp 12
            jp c, pr_got
            sub 12
            inc b
            jp pr_sub
pr_got:
            ld a, b
            ret

; AGI 5872h: object IX to the nearest place it may be, looking in a
; square spiral growing round it (left, down, right, up)
obj_fix_position:
            bit 3, (ix + O_FLAGS)
            jp nz, fp_start
            ld a, (horizon)         ; at or above the horizon: just below it
            ld e, a
            ld d, 0
            ld l, (ix + O_Y)
            ld h, (ix + O_Y + 1)
            inc de
            call cmp_signed
            jp nc, fp_start
            ld (ix + O_Y), e
            ld (ix + O_Y + 1), d
fp_start:
            xor a
            ld (fp_dir), a
            inc a
            ld (fp_count), a
            ld (fp_len), a
fp_try:
            call pos_ok
            jp nz, fp_move
            call collides
            jp nz, fp_move
            call can_be_here
            ret z
fp_move:
            ld a, (fp_dir)
            or a
            jp nz, fp_d1
            ld de, O_X              ; left
            call obj_dec
            call fp_counted
            ret nz
            ld a, 1
            jp fp_turn
fp_d1:
            cp 1
            jp nz, fp_d2
            ld de, O_Y              ; down
            call obj_inc
            call fp_counted
            ret nz
            ld a, 2
            jp fp_grow
fp_d2:
            cp 2
            jp nz, fp_d3
            ld de, O_X              ; right
            call obj_inc
            call fp_counted
            ret nz
            ld a, 3
            jp fp_turn
fp_d3:
            ld de, O_Y              ; up
            call obj_dec
            call fp_counted
            ret nz
            xor a
fp_grow:
            ld (fp_dir), a
            ld hl, fp_len
            inc (hl)
            ld a, (hl)
            ld (fp_count), a
            jp fp_try
fp_turn:
            ld (fp_dir), a
            ld a, (fp_len)
            ld (fp_count), a
            jp fp_try
; Z if the count ran out (time to turn); else (NZ) jumps back to try
fp_counted:
            ld hl, fp_count
            dec (hl)
            ret z
            pop hl                  ; (not turning: try again)
            jp fp_try

; the object's word at IX + DE, one more / one less
obj_inc:
            push ix
            pop hl
            add hl, de
            inc (hl)
            ret nz
            inc hl
            inc (hl)
            ret
obj_dec:
            push ix
            pop hl
            add hl, de
            ld a, (hl)
            dec (hl)
            or a
            ret nz
            inc hl
            dec (hl)
            ret

fp_dir:     db 0
fp_count:   db 0
fp_len:     db 0

; ------------------------------------------------------------------ the lists of drawn objects

; AGI 691Dh / 693Eh: animated, drawn, and updating (or not)
; IY = the list (G_UPD or G_STAT): the objects that belong in it, nearest
; the top first (AGI 0358h), each with its place and size (AGI 042Fh)
list_build:
            ld a, (iy + 0)              ; (a list is empty when built)
            or a
            call nz, list_erase
            ld (lb_list), iy
            ld a, OF_ANIMATED | OF_DRAWN | OF_UPDATE
            ld (lb_want), a
            push iy
            pop hl
            ld de, G_UPD
            or a
            sbc hl, de
            jp z, lb_upd
            ld a, OF_ANIMATED | OF_DRAWN
            ld (lb_want), a
lb_upd:
            ; the sort key of each object that belongs (FFh: doesn't)
            ld ix, G_OBJS
            ld hl, lb_keys
            ld a, (agi_nobjs)
            ld b, a
lb_key:
            ld a, (ix + O_FLAGS)
            and OF_ANIMATED | OF_DRAWN | OF_UPDATE
            ld c, a
            ld a, (lb_want)
            cp c
            ld a, $FF
            jp nz, lb_put
            bit 2, (ix + O_FLAGS)   ; a fixed priority: its band's top row (AGI 4CBBh)
            ld a, (ix + O_Y)
            jp z, lb_put
            ld a, (ix + O_PRIORITY) ; (priority - 5) * 12 + 48
            sub 5
            ld c, a
            add a, a
            add a, c
            add a, a
            add a, a
            add a, 48
lb_put:
            ld (hl), a
            inc hl
            ld de, OBJ_SIZE
            add ix, de
            djnz lb_key
lb_pick:
            ld hl, lb_keys          ; the lowest key left
            ld a, (agi_nobjs)
            ld b, a
            ld c, $FF               ; (the best so far)
            ld d, $FF               ; (its number)
            ld e, 0
lb_look:
            ld a, (hl)
            cp c
            jp nc, lb_look_next
            ld c, a
            ld d, e
lb_look_next:
            inc hl
            inc e
            djnz lb_look
            ld a, d
            cp $FF
            ret z                   ; none left
            ld e, d                 ; that one's done
            ld d, 0
            ld hl, lb_keys
            add hl, de
            ld (hl), $FF
            ld a, e
            call obj_ix
            call list_add
            jp lb_pick

lb_list:    dw 0
lb_want:    db 0
lb_keys:    ds MAX_OBJS

; object IX at the end of the list lb_list, with room for what's under it
list_add:
            ld iy, (lb_list)
            ld a, (iy + 0)
            inc (iy + 0)
            ld l, a                 ; its entry: 1 + count * 8
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            inc hl
            ld de, (lb_list)
            add hl, de
            push hl
            pop iy
            ld a, (ix + O_NUM)
            ld (iy + BL_OBJ), a
            ld a, (ix + O_X)
            ld (iy + BL_X), a
            ld a, (ix + O_Y)        ; the top row: y - h + 1
            sub (ix + O_YSIZE)
            inc a
            ld (iy + BL_Y), a
            ld a, (ix + O_XSIZE)
            ld (iy + BL_W), a
            ld a, (ix + O_YSIZE)
            ld (iy + BL_H), a
            ld (ix + O_BLIT), 1
            ld (ix + O_BLIT + 1), 0
            ; room: w * h bytes, in the page in use if they fit
            ld e, (ix + O_XSIZE)
            ld d, 0
            ld l, (ix + O_YSIZE)
            ld h, d
            call mul16              ; HL = the bytes
            push hl
            ld de, (blit_free)      ; (offset in the page)
            add hl, de
            ld de, $2001
            call cmp_signed
            jp c, la_fits
            ld a, (blit_page)       ; on to the next page
            inc a
            cp 4
            jp c, la_page
            pop hl
            ld b, a
            ld a, E_BLIT
            call agi_fail
            ld (iy + BL_W), 0       ; (nothing saved)
            ld (iy + BL_H), 0
            ret
la_page:
            ld (blit_page), a
            ld hl, 0
            ld (blit_free), hl
la_fits:
            ld a, (blit_page)
            ld (iy + BL_PAGE), a
            ld hl, (blit_free)
            ld (iy + BL_PTR), l
            ld (iy + BL_PTR + 1), h
            pop de
            add hl, de
            ld (blit_free), hl
            ret

blit_page:  db 0                    ; the page in use (0-3: BLIT_PAGE1-4)
blit_free:  dw 0                    ; and where its room starts
blit_pages: db BLIT_PAGE1, BLIT_PAGE2, BLIT_PAGE3, BLIT_PAGE4

; IY = an entry: its page mapped at WINDOW, HL = where its saved bytes are
blit_where:
            ld a, (iy + BL_PAGE)
            ld e, a
            ld d, 0
            ld hl, blit_pages
            add hl, de
            ld a, (hl)
            nextreg $57, a
            ld l, (iy + BL_PTR)
            ld a, (iy + BL_PTR + 1)
            or WINDOW >> 8
            ld h, a
            ret

; IY = an entry: save the picture under it (AGI 9CF9h); rows past the
; buffer's bottom save as 0
blit_save:
            ld a, (iy + BL_H)
            or a
            ret z
            call blit_where
            ex de, hl               ; DE: the saved bytes
            ld c, (iy + BL_Y)
            ld b, (iy + BL_H)
bls_row:
            push bc
            ld a, c
            cp PIC_H
            jp nc, bls_zero
            ld b, (iy + BL_X)
            call buf_addr
            ld c, (iy + BL_W)
            ld b, 0
            ldir
            jp bls_next
bls_zero:
            ld b, (iy + BL_W)
            xor a
bls_z:
            ld (de), a
            inc de
            djnz bls_z
bls_next:
            pop bc
            inc c
            djnz bls_row
            ret

; IY = an entry: put back what was under it (AGI 9D38h), and note it to
; show (the screen)
blit_restore:
            ld a, (iy + BL_H)
            or a
            ret z
            call blit_where
            ld c, (iy + BL_Y)
            ld b, (iy + BL_H)
blr_row:
            push bc
            ld a, c
            cp PIC_H
            jp nc, blr_skip
            push hl
            ld b, (iy + BL_X)
            call buf_addr
            ex de, hl
            pop hl
            ld c, (iy + BL_W)
            ld b, 0
            ldir
            jp blr_next
blr_skip:
            ld e, (iy + BL_W)
            ld d, 0
            add hl, de
blr_next:
            pop bc
            inc c
            djnz blr_row
            jp dirty_add

; IY = a list: draw it, the first entry first (AGI 045Eh)
list_draw:
            ld b, (iy + 0)
            inc b
            dec b
            ret z
            push iy
            pop hl
            inc hl
ld_next:
            push bc
            push hl
            push hl
            pop iy
            call blit_save
            ld a, (iy + BL_OBJ)
            call obj_ix
            call obj_draw_cel
            pop hl
            push hl
            pop iy
            call dirty_add
            ld de, BL_SIZE
            add hl, de
            pop bc
            djnz ld_next
            ret

; IY = a list: put back what was under each, the last first (AGI 0307h),
; and empty it (AGI 032Dh)
list_erase:
            ld a, (iy + 0)
            or a
            ret z
            ld (le_list), iy
            ld b, a
            ld l, a                 ; the last entry: 1 + (count - 1) * 8
            dec l
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            inc hl
            push iy
            pop de
            add hl, de
le_next:
            push bc
            push hl
            push hl
            pop iy
            call blit_restore
            ld a, (iy + BL_OBJ)
            call obj_ix
            xor a
            ld (ix + O_BLIT), a
            ld (ix + O_BLIT + 1), a
            pop hl
            ld de, -BL_SIZE
            add hl, de
            pop bc
            djnz le_next
            ld iy, (le_list)        ; the room it took is free again
            ld a, (iy + 1 + BL_PAGE)
            ld (blit_page), a
            ld l, (iy + 1 + BL_PTR)
            ld h, (iy + 1 + BL_PTR + 1)
            ld (blit_free), hl
            ld (iy + 0), 0
            ret

le_list:    dw 0

objs_forget:
            xor a
            ld (G_UPD), a
            ld (G_STAT), a
            ld (blit_page), a
            ld hl, 0
            ld (blit_free), hl
            ret

; AGI 0488h: IY = a list: note which of its objects stopped moving
list_note_moves:
            ld a, (iy + 0)
            or a
            ret z
            ld b, a
            ld l, a
            dec l
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            inc hl
            push iy
            pop de
            add hl, de
lnm_next:
            push bc
            push hl
            ld a, (hl)              ; (BL_OBJ)
            call obj_ix
            ld a, (ix + O_CEL_OFS)  ; AGI 569Ah
            ld (ix + O_PREV_CEL), a
            ld a, (ix + O_CEL_OFS + 1)
            ld (ix + O_PREV_CEL + 1), a
            ld a, (ix + O_STEP_CNT)
            cp (ix + O_STEP_TIME)
            jp nz, lnm_skip
            ld a, (ix + O_X)
            cp (ix + O_PREV_X)
            jp nz, lnm_moved
            ld a, (ix + O_X + 1)
            cp (ix + O_PREV_X + 1)
            jp nz, lnm_moved
            ld a, (ix + O_Y)
            cp (ix + O_PREV_Y)
            jp nz, lnm_moved
            ld a, (ix + O_Y + 1)
            cp (ix + O_PREV_Y + 1)
            jp nz, lnm_moved
            set 6, (ix + O_FLAGS + 1)   ; OH_STOPPED
            jp lnm_skip
lnm_moved:
            ld a, (ix + O_X)
            ld (ix + O_PREV_X), a
            ld a, (ix + O_X + 1)
            ld (ix + O_PREV_X + 1), a
            ld a, (ix + O_Y)
            ld (ix + O_PREV_Y), a
            ld a, (ix + O_Y + 1)
            ld (ix + O_PREV_Y + 1), a
            res 6, (ix + O_FLAGS + 1)
lnm_skip:
            pop hl
            ld de, -BL_SIZE
            add hl, de
            pop bc
            djnz lnm_next
            ret

objs_erase_all:                     ; AGI 698Dh
            push ix
            ld iy, G_UPD
            call list_erase
            ld iy, G_STAT
            call list_erase
            pop ix
            ret

objs_draw_all:                      ; AGI 69C7h
            push ix
            ld iy, G_STAT
            call list_build
            ld iy, G_STAT
            call list_draw
            ld iy, G_UPD
            call list_build
            ld iy, G_UPD
            call list_draw
            pop ix
            ret

objs_draw_updating:
            push ix
            ld iy, G_UPD
            call list_build
            ld iy, G_UPD
            call list_draw
            pop ix
            ret

objs_draw_static:
            push ix
            ld iy, G_STAT
            call list_build
            ld iy, G_STAT
            call list_draw
            pop ix
            ret

objs_note_moves_all:                ; AGI 69E4h
            push ix
            ld iy, G_STAT
            call list_note_moves
            ld iy, G_UPD
            call list_note_moves
            pop ix
            ret

; AGI 0A06h: draw object IX
obj_draw:
            ld a, (ix + O_CEL_OFS)
            or (ix + O_CEL_OFS + 1)
            jp nz, od_cel
            ld b, (ix + O_NUM)
            ld a, E_CEL
            jp agi_fail
od_cel:
            bit 0, (ix + O_FLAGS)
            ret nz
            set 4, (ix + O_FLAGS)
            call obj_fix_position
            call obj_note_cel
            ld a, (ix + O_X)
            ld (ix + O_PREV_X), a
            ld a, (ix + O_X + 1)
            ld (ix + O_PREV_X + 1), a
            ld a, (ix + O_Y)
            ld (ix + O_PREV_Y), a
            ld a, (ix + O_Y + 1)
            ld (ix + O_PREV_Y + 1), a
            push ix
            ld iy, G_UPD
            call list_erase
            pop ix
            set 0, (ix + O_FLAGS)
            call objs_draw_updating
            call obj_note_cel       ; AGI 569Ah
            res 4, (ix + O_FLAGS + 1)
            ret

; prev cel = cel
obj_note_cel:
            ld a, (ix + O_CEL_OFS)
            ld (ix + O_PREV_CEL), a
            ld a, (ix + O_CEL_OFS + 1)
            ld (ix + O_PREV_CEL + 1), a
            ret

; AGI 0AABh: erase object IX
obj_erase:
            bit 0, (ix + O_FLAGS)
            ret z
            push ix
            ld iy, G_UPD
            call list_erase
            pop ix
            ld a, (ix + O_FLAGS)
            and OF_UPDATE
            ld (oe_upd), a
            jp nz, oe_upd_only
            push ix
            ld iy, G_STAT
            call list_erase
            pop ix
oe_upd_only:
            res 0, (ix + O_FLAGS)
            ld a, (oe_upd)
            or a
            call z, objs_draw_static
            call objs_draw_updating
            jp obj_note_cel

oe_upd:     db 0

obj_stop_update:                    ; AGI 6A7Dh
            bit 4, (ix + O_FLAGS)
            ret z
            call objs_erase_all
            res 4, (ix + O_FLAGS)
            jp objs_draw_all

obj_start_update:                   ; AGI 6A9Bh
            bit 4, (ix + O_FLAGS)
            ret nz
            call objs_erase_all
            set 4, (ix + O_FLAGS)
            jp objs_draw_all

; A = an object: animated (AGI 04F5h)
obj_animate:
            ld hl, agi_nobjs
            cp (hl)
            jp c, oa_ok
            ld b, a
            ld a, E_OBJECT
            jp agi_fail
oa_ok:
            call obj_ix
            bit 6, (ix + O_FLAGS)
            ret nz
            ld (ix + O_FLAGS), OF_ANIMATED | OF_UPDATE | OF_CYCLING
            ld (ix + O_FLAGS + 1), 0
            xor a
            ld (ix + O_MOTION), a
            ld (ix + O_CYCLE), a
            ld (ix + O_DIR), a
            ret

objs_unanimate_all:                 ; AGI 053Dh
            call objs_erase_all
            ld ix, G_OBJS
            ld a, (agi_nobjs)
            ld b, a
oua_next:
            ld a, (ix + O_FLAGS)
            and 255 - (OF_ANIMATED | OF_DRAWN)
            ld (ix + O_FLAGS), a
            ld de, OBJ_SIZE
            add ix, de
            djnz oua_next
            ret

; ------------------------------------------------------------------ drawing a cel

; AGI 9D75h: object IX's cel into the buffer, behind anything with a
; higher priority. Control lines (priority 0-2) keep their priority if
; the first real line below them isn't in front. Sets f1 if ego is hidden.
obj_draw_cel:
            call obj_cel_open
            ld a, 1
            ld (oc_hidden), a
            ld a, (ix + O_PRIORITY)
            add a, a
            add a, a
            add a, a
            add a, a
            ld (oc_pri), a
            ld (oc_pri_or + 1), a   ; (the loop below has it built in)
            inc a
            ld (oc_pri_cp + 1), a
            ld a, (cel_key)
            ld (oc_key + 1), a
            ld a, (ix + O_Y)        ; the top row: (y - h + 1) as a byte
            sub (ix + O_YSIZE)
            inc a
            ld l, a
            ld h, 0
            ld (oc_row), hl
            ld a, (cel_h)
            or a
            jp z, oc_end
            ld (cd_rows), a
oc_next_row:
            call cel_decode         ; the row into cel_row (flipped if need be)
            ld hl, (oc_row)
            ld de, PIC_H
            or a
            sbc hl, de
            jp nc, oc_skip_row      ; past the buffer's bottom
            add hl, de
            ld a, l                 ; HL = row * 160 + x
            ld c, a
            ld b, 0
            push bc
            call buf_addr           ; (B = 0: the row's start)
            pop bc
            ld e, (ix + O_X)
            ld d, 0
            add hl, de
            ld a, (cel_w)           ; B: the pixels, but none past the buffer's end
            ld b, a
            or a
            jp z, oc_row_done
            push hl
            ld e, a
            add hl, de
            ld de, BUF + BUF_SIZE
            or a
            sbc hl, de              ; HL = how far past the end the row goes
            jp c, oc_fits
            jp z, oc_fits
            ld a, b
            sub l
            ld b, a
            jp c, oc_none
            jp nz, oc_fits
oc_none:
            pop hl
            jp oc_row_done
oc_fits:
            pop hl
            ld de, cel_row
oc_px:
            ld a, (de)              ; the colour
oc_key:     cp 0                    ; (the cel's see-through colour)
            jp z, oc_px_next
            ld c, a
            ld a, (hl)              ; the priority here
            and $F0
            cp $30
            jp c, oc_ctrl
oc_pri_cp:  cp 0                    ; (the object's priority + 1): drawn if here <= it
            jp nc, oc_px_next       ; something in front
oc_pri_or:  ld a, 0                 ; (the object's priority)
            or c
            ld (hl), a
            xor a
            ld (oc_hidden), a
oc_px_next:
            inc hl
            inc de
            djnz oc_px
            jp oc_row_done
oc_ctrl:
            ; a control line (0-2): the first real priority below it decides
            push bc
            push hl
            ld b, 0
oc_below:
            ld a, h                 ; (while below 6860h)
            cp (BUF + $6860) >> 8
            jp c, oc_b_go
            jp nz, oc_b_end
            ld a, l
            cp $60
            jp nc, oc_b_end
oc_b_go:
            push de
            ld de, BUF_W
            add hl, de
            pop de
            ld a, (hl)
            and $F0
            ld b, a
            cp $30
            jp c, oc_below
oc_b_end:
            pop hl
            ld a, (oc_pri)
            cp b
            pop bc
            jp c, oc_px_next        ; what's below is in front
            ld a, (hl)              ; the control line stays, with the colour
            and $F0
            or c
            ld (hl), a
            xor a
            ld (oc_hidden), a
            jp oc_px_next
oc_skip_row:
oc_row_done:
            ld hl, (oc_row)
            inc hl
            ld (oc_row), hl
            ld a, (cd_rows)
            dec a
            ld (cd_rows), a
            jp nz, oc_next_row
oc_end:
            ld a, (ix + O_NUM)
            or a
            ret nz
            ld a, (oc_hidden)
            ld (G_FLAGS + F_EGO_HIDDEN), a
            ret

oc_hidden:  db 0
oc_pri:     db 0
oc_row:     dw 0

; ------------------------------------------------------------------ each cycle

; AGI 48B3h: the next cel for cycling object IX
obj_advance_cel:
            bit 4, (ix + O_FLAGS + 1)   ; the cel was just set: not this time
            jp z, adv_go
            res 4, (ix + O_FLAGS + 1)
            ret
adv_go:
            ld c, (ix + O_CEL)
            ld a, (ix + O_CELS)
            dec a
            ld b, a                 ; B: the last cel
            ld a, (ix + O_CYCLE)
            or a
            jp nz, adv_1
            inc c                   ; normal
            ld a, b
            cp c
            jp nc, adv_set
            ld c, 0
            jp adv_set
adv_1:
            cp 1
            jp nz, adv_2
            ld a, c                 ; end of loop
            cp b
            jp nc, adv_done
            inc c
            ld a, c
            cp b
            jp z, adv_done
            jp adv_set
adv_2:
            cp 2
            jp nz, adv_3
            ld a, c                 ; reverse loop
            or a
            jp z, adv_done
            dec c
            jp z, adv_done
            jp adv_set
adv_3:
            ld a, c                 ; reverse
            or a
            jp z, adv_wrap
            dec c
            jp adv_set
adv_wrap:
            ld c, b
            jp adv_set
adv_done:
            push bc
            ld a, (ix + O_PARM)
            call flag_set
            pop bc
            res 5, (ix + O_FLAGS)
            xor a
            ld (ix + O_DIR), a
            ld (ix + O_CYCLE), a
adv_set:
            ld a, c
            jp obj_set_cel

; AGI 16EDh: A = the direction from (HL, DE) to (BC: x, y as words in
; dt_tx, dt_ty), within dt_step
direction_to:
            ld (dt_x), hl
            ld (dt_y), de
            ld hl, (dt_tx)          ; dx = tx - x
            ld de, (dt_x)
            or a
            sbc hl, de
            call dt_axis
            ld (dt_cx), a
            ld hl, (dt_ty)
            ld de, (dt_y)
            or a
            sbc hl, de
            call dt_axis            ; cy * 6 + cx * 2: (cy * 3 + cx) * 2
            ld b, a
            add a, a
            add a, b
            ld b, a
            ld a, (dt_cx)
            add a, b
            add a, a
            ld e, a
            ld d, 0
            ld hl, dir_to
            add hl, de
            ld a, (hl)
            ret
; HL = a difference: A = 0 if <= -step, 2 if >= step, else 1 (AGI 172Dh)
dt_axis:
            ld a, (dt_step)
            ld e, a
            ld d, 0
            push hl
            add hl, de              ; d + step <= 0?
            dec hl
            bit 7, h
            pop hl
            ld a, 0
            ret nz
            or a
            sbc hl, de              ; d - step >= 0?
            bit 7, h
            ld a, 2
            ret z
            dec a
            ret

dt_x:       dw 0
dt_y:       dw 0
dt_tx:      dw 0
dt_ty:      dw 0
dt_step:    db 0
dt_cx:      db 0

; AGI 16B9h: object IX's move.obj has finished
obj_move_done:
            ld a, (ix + O_PARM + 2)
            ld (ix + O_STEP_SIZE), a
            ld a, (ix + O_PARM + 3)
            call flag_set
            ld (ix + O_MOTION), 0
            ld a, (ix + O_NUM)
            or a
            ret nz
            inc a
            ld (player_control), a
            xor a
            ld (G_VARS + V_EGO_DIR), a
            ret

; AGI 1672h: object IX's direction to where move.obj sends it
obj_motion_move:
            ld a, (ix + O_PARM)
            ld l, a
            ld h, 0
            ld (dt_tx), hl
            ld a, (ix + O_PARM + 1)
            ld l, a
            ld (dt_ty), hl
            ld a, (ix + O_STEP_SIZE)
            ld (dt_step), a
            ld l, (ix + O_X)
            ld h, (ix + O_X + 1)
            ld e, (ix + O_Y)
            ld d, (ix + O_Y + 1)
            call direction_to
            ld (ix + O_DIR), a
            ld b, a
            ld a, (ix + O_NUM)
            or a
            jp nz, omm_dir
            ld a, b
            ld (G_VARS + V_EGO_DIR), a
omm_dir:
            ld a, b
            or a
            ret nz
            jp obj_move_done

; AGI 3F5Ah: object IX wanders
obj_motion_wander:
            ld a, (ix + O_PARM)
            dec (ix + O_PARM)
            or a
            jp z, omw_new
            bit 6, (ix + O_FLAGS + 1)
            ret z
omw_new:
            call agi_random         ; AGI 3FA3h: a new way, for a while
            ld l, a
            ld h, 0
            ld c, 9
            call div16_8
            ld (ix + O_DIR), a
            ld b, a
            ld a, (ix + O_NUM)
            or a
            jp nz, omw_time
            ld a, b
            ld (G_VARS + V_EGO_DIR), a
omw_time:
            ld a, (ix + O_PARM)
            cp 6
            ret nc
            call agi_random
            ld l, a
            ld h, 0
            ld c, 51
            call div16_8
            ld (ix + O_PARM), a
            jp omw_time

; AGI 0B36h: object IX follows ego
obj_motion_follow:
            push ix
            ld ix, G_OBJS
            call obj_mid_x          ; ego's middle
            ld (dt_tx), hl
            ld l, (ix + O_Y)
            ld h, (ix + O_Y + 1)
            ld (dt_ty), hl
            pop ix
            call obj_mid_x
            ld (of_ox), hl
            ld a, (ix + O_PARM)
            ld (dt_step), a
            ld e, (ix + O_Y)
            ld d, (ix + O_Y + 1)
            call direction_to
            or a
            jp nz, of_away
            ld (ix + O_DIR), a      ; there
            ld (ix + O_MOTION), a
            ld a, (ix + O_PARM + 1)
            jp flag_set
of_away:
            ld (of_dir), a
            ld a, (ix + O_PARM + 2)
            cp $FF
            jp nz, of_not_new
            ld (ix + O_PARM + 2), 0
            jp of_count
of_not_new:
            bit 6, (ix + O_FLAGS + 1)
            jp z, of_count
of_rand:
            call agi_random         ; stopped: a random way, for a while
            ld l, a
            ld h, 0
            ld c, 9
            call div16_8
            or a
            jp z, of_rand
            ld (ix + O_DIR), a
            ; how far: (|y - ego.y| + |x - ego.x|) / 2 + 1
            ld l, (ix + O_Y)
            ld h, (ix + O_Y + 1)
            ld de, (dt_ty)
            or a
            sbc hl, de
            call abs_hl
            push hl
            ld hl, (of_ox)
            ld de, (dt_tx)
            or a
            sbc hl, de
            call abs_hl
            pop de
            add hl, de
            srl h
            rr l
            inc hl
            ld (of_d), hl
            ld e, (ix + O_STEP_SIZE)
            ld d, 0
            ex de, hl               ; d <= step: step
            or a
            sbc hl, de
            jp c, of_far
            ld a, (ix + O_STEP_SIZE)
            ld (ix + O_PARM + 2), a
            ret
of_far:
            call agi_random         ; random % d, at least step
            ld l, a
            ld h, 0
            ld de, (of_d)
            call div16_16
            ld a, l
            ld (ix + O_PARM + 2), a
            cp (ix + O_STEP_SIZE)
            jp c, of_far
            ret
of_count:
            ld a, (ix + O_PARM + 2)
            or a
            jp z, of_go
            ld b, (ix + O_STEP_SIZE) ; (signed) parm2 >= step: less a step, else 0
            ld a, (ix + O_PARM + 2)
            sub b
            jp pe, of_ovf
            jp p, of_less
            xor a
            jp of_less_put
of_ovf:
            jp m, of_less           ; (overflowed: the sign is the other way)
            xor a
            jp of_less_put
of_less:
            ld a, (ix + O_PARM + 2)
            sub b
of_less_put:
            ld (ix + O_PARM + 2), a
            ret
of_go:
            ld a, (of_dir)
            ld (ix + O_DIR), a
            ret

of_ox:      dw 0
of_d:       dw 0
of_dir:     db 0

; HL = HL mod DE (HL < 256 here, DE > 0)
div16_16:
            or a
dd_sub:
            sbc hl, de
            jp nc, dd_sub
            add hl, de
            ret

; AGI 7B1Fh: (HL, DE) inside the block? NZ if so
in_block:
            ld a, h                 ; (negative or past 255: outside)
            or d
            jp nz, ib_out
            ld a, (block_box)       ; x1 < x < x2, y1 < y < y2
            cp l
            jp nc, ib_out
            ld a, (block_box + 2)
            ld b, a
            ld a, l
            cp b
            jp nc, ib_out
            ld a, (block_box + 1)
            cp e
            jp nc, ib_out
            ld a, (block_box + 3)
            ld b, a
            ld a, e
            cp b
            jp nc, ib_out
            or 1
            ret
ib_out:
            xor a
            ret

; AGI 06D9h: object IX stops at the edge of the block
obj_check_block:
            ld l, (ix + O_X)
            ld h, (ix + O_X + 1)
            ld e, (ix + O_Y)
            ld d, (ix + O_Y + 1)
            push hl
            push de
            call in_block
            ld (cb_was), a
            pop de
            pop hl
            ld a, (ix + O_DIR)      ; one step on
            add a, a
            ld c, a
            ld b, 0
            push hl
            ld hl, dir_dx
            add hl, bc
            ld a, (hl)
            ld hl, dir_dy
            add hl, bc
            ld c, (hl)
            pop hl
            ld b, (ix + O_STEP_SIZE)
            call step_by            ; HL += A * step
            ex de, hl
            ld a, c
            call step_by
            ex de, hl
            call in_block
            ld b, a
            ld a, (cb_was)
            cp b
            jp nz, ocb_crossed
            res 7, (ix + O_FLAGS)
            ret
ocb_crossed:
            set 7, (ix + O_FLAGS)
            xor a
            ld (ix + O_DIR), a
            ld a, (ix + O_NUM)
            or a
            ret nz
            ld (G_VARS + V_EGO_DIR), a
            ret

cb_was:     db 0

; HL += A (-1, 0 or 1) * B. Keeps BC, DE.
step_by:
            or a
            ret z
            push de
            ld e, b
            ld d, 0
            cp 1
            jp z, sb_add
            or a                    ; -1: back
            sbc hl, de
            pop de
            ret
sb_add:
            add hl, de
            pop de
            ret

; AGI 067Ah: object IX's motion this cycle
obj_motion:
            ld a, (ix + O_MOTION)
            cp 1
            call z, obj_motion_wander
            ld a, (ix + O_MOTION)
            cp 2
            jp nz, om_3
            call obj_motion_follow
            jp om_block
om_3:
            cp 3
            call z, obj_motion_move
om_block:
            ld a, (block_on)
            or a
            jp nz, om_blocked
            res 7, (ix + O_FLAGS)
            ret
om_blocked:
            bit 1, (ix + O_FLAGS)
            ret nz
            ld a, (ix + O_DIR)
            or a
            ret z
            jp obj_check_block

; AGI 0644h: each updating object's motion, when it's about to step
objs_motion:
            ld ix, G_OBJS
            ld a, (agi_nobjs)
            ld b, a
omo_next:
            push bc
            ld a, (ix + O_FLAGS)
            and OF_ANIMATED | OF_DRAWN | OF_UPDATE
            cp OF_ANIMATED | OF_DRAWN | OF_UPDATE
            jp nz, omo_skip
            ld a, (ix + O_STEP_CNT)
            cp 1
            call z, obj_motion
omo_skip:
            ld de, OBJ_SIZE
            add ix, de
            pop bc
            djnz omo_next
            ret

; AGI 150Ah: every updating object one step on
objs_move:
            xor a
            ld (G_VARS + V_OBJ_EDGE), a
            ld (G_VARS + V_OBJ_TOUCH), a
            ld (G_VARS + V_EGO_EDGE), a
            ld ix, G_OBJS
            ld a, (agi_nobjs)
            ld b, a
omv_next:
            push bc
            ld a, (ix + O_FLAGS)
            and OF_ANIMATED | OF_DRAWN | OF_UPDATE
            cp OF_ANIMATED | OF_DRAWN | OF_UPDATE
            jp nz, omv_skip
            ld a, (ix + O_STEP_CNT)
            or a
            jp z, omv_step
            dec (ix + O_STEP_CNT)
            jp nz, omv_skip
omv_step:
            call obj_step
omv_skip:
            ld de, OBJ_SIZE
            add ix, de
            pop bc
            djnz omv_next
            ret

; object IX's step (a part of AGI 150Ah)
obj_step:
            ld a, (ix + O_STEP_TIME)
            ld (ix + O_STEP_CNT), a
            xor a
            ld (os_edge), a
            ld l, (ix + O_X)
            ld h, (ix + O_X + 1)
            ld (os_ox), hl
            ld e, (ix + O_Y)
            ld d, (ix + O_Y + 1)
            ld (os_oy), de
            bit 2, (ix + O_FLAGS + 1)   ; just repositioned: no step
            jp nz, os_clamp
            ld a, (ix + O_DIR)
            add a, a
            ld c, a
            ld b, 0
            push hl
            ld hl, dir_dx
            add hl, bc
            ld a, (hl)
            ld hl, dir_dy
            add hl, bc
            ld c, (hl)
            pop hl
            ld b, (ix + O_STEP_SIZE)
            call step_by
            ex de, hl
            ld a, c
            call step_by
            ex de, hl
os_clamp:
            ; HL = x, DE = y
            bit 7, h                ; x < 0: 0, edge 4
            jp z, os_x_right
            ld hl, 0
            ld a, 4
            ld (os_edge), a
            jp os_y
os_x_right:
            push hl                 ; x + w > 160: 160 - w, edge 2
            push de
            ld e, (ix + O_XSIZE)
            ld d, (ix + O_XSIZE + 1)
            add hl, de
            ld de, PIC_W + 1
            call cmp_signed
            pop de
            pop hl
            jp c, os_y
            ld l, (ix + O_XSIZE)
            ld h, (ix + O_XSIZE + 1)
            push de
            ex de, hl
            ld hl, PIC_W
            or a
            sbc hl, de
            pop de
            ld a, 2
            ld (os_edge), a
os_y:
            ld (ix + O_X), l
            ld (ix + O_X + 1), h
            ex de, hl               ; HL = y
            push hl                 ; y - h < -1: h - 1, edge 1
            ld e, (ix + O_YSIZE)
            ld d, (ix + O_YSIZE + 1)
            or a
            sbc hl, de
            ld de, -1
            call cmp_signed
            pop hl
            jp nc, os_y_bottom
            ld l, (ix + O_YSIZE)
            ld h, (ix + O_YSIZE + 1)
            dec hl
            ld a, 1
            ld (os_edge), a
            jp os_y_set
os_y_bottom:
            ld de, PIC_H            ; y > 167: 167, edge 3
            call cmp_signed
            jp c, os_horizon
            ld hl, PIC_H - 1
            ld a, 3
            ld (os_edge), a
            jp os_y_set
os_horizon:
            bit 3, (ix + O_FLAGS)   ; at or above the horizon: below it, edge 1
            jp nz, os_y_set
            ld a, (horizon)
            ld e, a
            ld d, 0
            inc de
            call cmp_signed         ; y < horizon + 1
            jp nc, os_y_set
            ex de, hl
            ld a, 1
            ld (os_edge), a
os_y_set:
            ld (ix + O_Y), l
            ld (ix + O_Y + 1), h
            call collides
            jp nz, os_back
            call can_be_here
            jp z, os_edges
os_back:
            ld hl, (os_ox)          ; can't be there: back, and the nearest place
            ld (ix + O_X), l
            ld (ix + O_X + 1), h
            ld hl, (os_oy)
            ld (ix + O_Y), l
            ld (ix + O_Y + 1), h
            xor a
            ld (os_edge), a
            call obj_fix_position
os_edges:
            ld a, (os_edge)
            or a
            jp z, os_done
            ld b, a
            ld a, (ix + O_NUM)
            or a
            jp nz, os_other
            ld a, b
            ld (G_VARS + V_EGO_EDGE), a
            jp os_moving
os_other:
            ld (G_VARS + V_OBJ_TOUCH), a
            ld a, b
            ld (G_VARS + V_OBJ_EDGE), a
os_moving:
            ld a, (ix + O_MOTION)
            cp 3
            call z, obj_move_done
os_done:
            res 2, (ix + O_FLAGS + 1)
            ret

os_edge:    db 0
os_ox:      dw 0
os_oy:      dw 0

; AGI 0563h: loops by direction, cel cycling, then move and draw again
objs_animate:
            xor a
            ld (oan_any), a
            ld ix, G_OBJS
            ld a, (agi_nobjs)
            ld b, a
oan_next:
            push bc
            ld a, (ix + O_FLAGS)
            and OF_ANIMATED | OF_DRAWN | OF_UPDATE
            cp OF_ANIMATED | OF_DRAWN | OF_UPDATE
            jp nz, oan_skip
            ld a, 1
            ld (oan_any), a
            ld c, 4                 ; the loop for its direction (4: none)
            bit 5, (ix + O_FLAGS + 1)
            jp nz, oan_loop
            ld a, (ix + O_LOOPS)
            cp 2
            jp z, oan_23
            cp 3
            jp z, oan_23
            cp 4
            jp nz, oan_loop
            ld hl, dir_loops4
            jp oan_table
oan_23:
            ld hl, dir_loops
oan_table:
            ld e, (ix + O_DIR)
            ld d, 0
            add hl, de
            ld c, (hl)
oan_loop:
            ld a, (ix + O_STEP_CNT)
            cp 1
            jp nz, oan_cycle
            ld a, c
            cp 4
            jp z, oan_cycle
            cp (ix + O_LOOP)
            call nz, obj_set_loop
oan_cycle:
            bit 5, (ix + O_FLAGS)
            jp z, oan_skip
            ld a, (ix + O_CYC_CNT)
            or a
            jp z, oan_skip
            dec (ix + O_CYC_CNT)
            jp nz, oan_skip
            call obj_advance_cel
            ld a, (ix + O_CYC_TIME)
            ld (ix + O_CYC_CNT), a
oan_skip:
            ld de, OBJ_SIZE
            add ix, de
            pop bc
            djnz oan_next
            ld a, (oan_any)
            or a
            ret z
            ld iy, G_UPD
            call list_erase
            call objs_move
            ld iy, G_UPD
            call list_build
            ld iy, G_UPD
            call list_draw
            ld iy, G_UPD
            call list_note_moves
            ld a, (G_OBJS + O_FLAGS + 1)
            and 255 - (OH_WATER | OH_LAND)
            ld (G_OBJS + O_FLAGS + 1), a
            ret

oan_any:    db 0

; ------------------------------------------------------------------ add.to.pic

; AGI 2D52h: c_args: view, loop, cel, x, y, priority (margin << 4 | priority)
add_to_pic:
            ld a, 5                 ; AGI 2D5Eh: in the script
            ld c, 0
            call script_add
            ld a, (c_args + 1)      ; (view, loop), (cel, x), (y, priority)
            ld c, a
            ld a, (c_args)
            call script_add
            ld a, (c_args + 3)
            ld c, a
            ld a, (c_args + 2)
            call script_add
            ld a, (c_args + 5)
            ld c, a
            ld a, (c_args + 4)
            call script_add
            ld ix, G_SCRATCH        ; DS:0EAC: an object of its own, number 0
            push ix
            pop hl
            ld d, h
            ld e, l
            inc de
            ld (hl), 0
            ld bc, OBJ_SIZE - 1
            ldir
            ld a, (c_args)
            call obj_set_view_any
            ld a, (c_args + 1)
            call obj_set_loop
            ld a, (c_args + 2)
            call obj_set_cel
            call obj_note_cel
            ld a, (c_args + 3)
            ld (ix + O_X), a
            ld (ix + O_PREV_X), a
            ld a, (c_args + 4)
            ld (ix + O_Y), a
            ld (ix + O_PREV_Y), a
            ld (ix + O_FLAGS), OF_IGN_HOR | OF_FIX_PRI
            ld (ix + O_FLAGS + 1), OH_IGN_OBJS
            ld (ix + O_PRIORITY), 15
            call obj_fix_position
            ld a, (c_args + 5)
            and $0F
            jp nz, atp_pri
            ld (ix + O_FLAGS), OF_IGN_HOR
            ld (ix + O_FLAGS + 1), 0
atp_pri:
            ld a, (c_args + 5)
            ld (ix + O_PRIORITY), a
            call objs_erase_all
            ld ix, G_SCRATCH
            call obj_add_to_pic
            jp objs_draw_all

; the view for the scratch object (any number: the check is the same)
obj_set_view_any:
            jp obj_set_view

; AGI 5707h: object IX's cel into the picture for good, and a box of the
; margin's control value round its base (unless that's 4 or more)
obj_add_to_pic:
            ld a, (ix + O_Y)
            call priority_of_row
            ld (atp_band), a
            ld a, (ix + O_PRIORITY)
            and $0F
            jp nz, atp_own
            ld a, (atp_band)
            or (ix + O_PRIORITY)
            ld (ix + O_PRIORITY), a
atp_own:
            ld a, (ix + O_PRIORITY)
            push af
            and $0F
            ld (ix + O_PRIORITY), a
            call obj_draw_cel
            pop af
            ld (ix + O_PRIORITY), a
            cp $40
            ret nc
            ; the height: rows up from the base in its priority band (+1)
            ld a, (ix + O_Y)
            ld c, a
            ld b, 1                 ; B: dh
atp_up:
            ld a, c
            or a
            jp z, atp_h
            dec c
            push bc
            ld a, c
            call priority_of_row
            pop bc
            ld e, a
            ld a, (atp_band)
            cp e
            jp nz, atp_h
            inc b
            jp atp_up
atp_h:
            ld a, (cel_h)           ; h = min(the cel's height, dh)
            cp b
            jp c, atp_hh
            ld a, b
atp_hh:
            ld (atp_hgt), a
            ld a, (ix + O_PRIORITY)
            and $F0
            ld (atp_ctl), a
            ld b, (ix + O_X)
            ld c, (ix + O_Y)
            call buf_addr
            ld (atp_base), hl
            ld a, (cel_w)           ; the base line (0: 256)
            ld b, a
atp_base_px:
            call atp_put
            inc hl
            djnz atp_base_px
            ld a, (atp_hgt)
            dec a
            ret z
            ld b, a                 ; the sides
            ld hl, (atp_base)
atp_side:
            ld de, -BUF_W
            add hl, de
            call atp_put
            push hl
            ld a, (cel_w)
            dec a
            ld e, a
            ld d, 0
            add hl, de
            call atp_put
            pop hl
            djnz atp_side
            ld a, (cel_w)           ; the top (w - 2 of them; 0: 256)
            sub 2
            ld b, a
atp_top:
            inc hl
            call atp_put
            djnz atp_top
            ret
; the control value at HL (inside the buffer)
atp_put:
            ld a, h
            cp (BUF + BUF_SIZE) >> 8
            ret nc
            ld a, (hl)
            and $0F
            ld c, a
            ld a, (atp_ctl)
            or c
            ld (hl), a
            ret

atp_band:   db 0
atp_hgt:    db 0
atp_ctl:    db 0
atp_base:   dw 0

; ------------------------------------------------------------------ the screen

; IY = a list entry: note its box, to show from the buffer at the end of
; the cycle (if the picture is up)
dirty_add:
            ld a, (dirty_n)
            cp DIRTY_MAX
            ret nc
            inc a
            ld (dirty_n), a
            dec a
            push hl
            add a, a
            add a, a
            ld l, a
            ld h, 0
            push de
            ld de, dirty
            add hl, de
            pop de
            ld a, (iy + BL_X)
            ld (hl), a
            inc hl
            ld a, (iy + BL_Y)
            ld (hl), a
            inc hl
            ld a, (iy + BL_W)
            ld (hl), a
            inc hl
            ld a, (iy + BL_H)
            ld (hl), a
            pop hl
            ret

; the boxes noted: from the buffer to the screen (if the picture is up)
dirty_show:
            call dirty_merge
            ld a, (dirty_n)
            or a
            ret z
            ld b, a
            xor a
            ld (dirty_n), a
            ld a, (pic_shown)
            or a
            ret z
            ld a, (text_mode)       ; (not over text.screen's page)
            or a
            ret nz
            ld hl, dirty
dsh_next:
            push bc
            ld b, (hl)
            inc hl
            ld c, (hl)
            inc hl
            ld d, (hl)
            inc hl
            ld e, (hl)
            inc hl
            push hl
            call show_rect
            pop hl
            pop bc
            djnz dsh_next
            ret

; Boxes that overlap become one, the box round both, so each part of the
; screen is copied once (a moving object's old and new places mostly
; overlap). Only how the screen is updated: the picture is the same.
dirty_merge:
            ld a, (dirty_n)
            cp 2
            ret c
            push ix
            push iy
            ld ix, dirty
            ld b, a
dm_i:
            dec b                   ; (B: the boxes after this one)
            jp z, dm_done
            ld a, (ix + 2)
            or a
            jp z, dm_next_i
            ld a, (ix + 1)          ; (boxes that wrap past row 255 are left alone)
            add a, (ix + 3)
            jp c, dm_next_i
            push ix
            pop iy
            ld c, b
dm_j:
            ld de, 4
            add iy, de
            ld a, (iy + 2)
            or a
            jp z, dm_next_j
            ld a, (iy + 1)
            add a, (iy + 3)
            jp c, dm_next_j
            ld a, (iy + 0)
            add a, (iy + 2)
            ld e, a
            ld a, (ix + 0)
            cp e
            jp nc, dm_next_j
            ld a, (ix + 0)
            add a, (ix + 2)
            ld e, a
            ld a, (iy + 0)
            cp e
            jp nc, dm_next_j
            ld a, (iy + 1)
            add a, (iy + 3)
            ld e, a
            ld a, (ix + 1)
            cp e
            jp nc, dm_next_j
            ld a, (ix + 1)
            add a, (ix + 3)
            ld e, a
            ld a, (iy + 1)
            cp e
            jp nc, dm_next_j
            ld a, (ix + 0)        ; the far edge: the larger of the two
            add a, (ix + 2)
            ld e, a
            ld a, (iy + 0)
            add a, (iy + 2)
            cp e
            jp nc, dm_e0
            ld a, e
dm_e0:
            ld e, a
            ld a, (ix + 0)        ; the near edge: the smaller
            cp (iy + 0)
            jp nc, dm_s0
            ld (iy + 0), a
dm_s0:
            ld a, e
            sub (iy + 0)
            ld (iy + 2), a
            ld a, (ix + 1)        ; the far edge: the larger of the two
            add a, (ix + 3)
            ld e, a
            ld a, (iy + 1)
            add a, (iy + 3)
            cp e
            jp nc, dm_e1
            ld a, e
dm_e1:
            ld e, a
            ld a, (ix + 1)        ; the near edge: the smaller
            cp (iy + 1)
            jp nc, dm_s1
            ld (iy + 1), a
dm_s1:
            ld a, e
            sub (iy + 1)
            ld (iy + 3), a
            ld (ix + 2), 0          ; (this one is in the other now)
            jp dm_next_i
dm_next_j:
            dec c
            jp nz, dm_j
dm_next_i:
            ld de, 4
            add ix, de
            jp dm_i
dm_done:
            pop iy
            pop ix
            ret

DIRTY_MAX   EQU 4 * MAX_OBJS
dirty_n:    db 0
dirty:      ds 4 * DIRTY_MAX
