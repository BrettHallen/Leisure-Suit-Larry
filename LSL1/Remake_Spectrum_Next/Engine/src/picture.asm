; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; picture.asm: draws an AGI picture into the screen buffer (BUF, slots 0-3),
; as the PC's interpreter does (its picture code from AGI 65AEh on; the
; Python port in Original_IBM/tools/extract_graphics.py is the reference,
; and test/run_nex.py checks every picture against it byte for byte).
;
; A picture is a list of commands (F0h-FFh), each followed by parameters
; (bytes below F0h). Both screens start white (visual 15) and red (priority
; 4), with drawing off for both:
;   F0 c  visual on, colour c         F1  visual off
;   F2 c  priority on, priority c     F3  priority off
;   F4    corners, y first: x y, then y x y x ...
;   F5    corners, x first: x y, then x y x y ...
;   F6    lines: x y, then x y pairs
;   F7    short lines: x y, then a byte a step (dx high nibble, dy low,
;         each a sign bit and 3 bits)
;   F8    flood fills: x y pairs
;   F9 p  the pen: bits 0-2 size, bit 4 square, bit 5 splatter
;   FA    pen plots: (a texture byte first if splatter) x y, repeated
;   FF    the end

; ------------------------------------------------------------------ reading the picture

; A = picture number: draw it into BUF. Carry if there's no such picture.
pic_draw:
            ld (pd_num), a
            ld e, T_PICTURE
            call res_find           ; (sets up pic_byte's reading)
            ret c
            ld hl, BUF              ; white, priority 4
            ld de, BUF + 1
            ld bc, BUF_SIZE - 1
            ld (hl), $4F
            ldir
            jp pd_start

; A = a picture: drawn over what the buffer holds (overlay.pic)
pic_overlay:
            ld (pd_num), a
            ld e, T_PICTURE
            call res_find
            ret c
pd_start:
            xor a
            ld (vis_on), a
            ld (pri_on), a
            ld (pat_code), a
            ld (pat_num), a
            ld a, 15
            ld (vis_col), a
            ld a, 4
            ld (pri_col), a
            call pen_update
pd_loop:
            call pic_byte
            cp $FF
            ret z                   ; (no carry: drawn)
            sub $F0
            jp c, pd_loop           ; (a stray parameter: skipped, as the PC does)
            add a, a
            ld l, a
            ld h, 0
            ld de, pd_table
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            ld de, pd_loop
            push de
            jp (hl)

pd_table:
            dw pc_vis_on, pc_vis_off, pc_pri_on, pc_pri_off
            dw pc_ycorner, pc_xcorner, pc_lines, pc_short
            dw pc_fill, pc_pen, pc_plot, pc_none
            dw pc_none, pc_none, pc_none, pc_none

; A = the next byte if it's a parameter (below F0h), with carry. If it's a
; command: no carry, and the next pic_byte gives it again.
pic_param:
            call pic_byte
            cp $F0
            ret c
            ld (pb_backed), a
            ld a, 1
            ld (pb_back), a
            or a
            ret

; B = x, C = y: the next two parameters, with carry. No carry if either is
; a command (as the PC: the x is used up if only the y was missing).
pic_coords:
            call pic_param
            ret nc
            ld b, a
            call pic_param
            ret nc
            ld c, a
            ret

; ------------------------------------------------------------------ the commands

pc_vis_on:
            call pic_byte
            and $0F
            ld (vis_col), a
            ld a, 1
            ld (vis_on), a
            jp pen_update
pc_vis_off:
            xor a
            ld (vis_on), a
            jp pen_update
pc_pri_on:
            call pic_byte
            and $0F
            ld (pri_col), a
            ld a, 1
            ld (pri_on), a
            jp pen_update
pc_pri_off:
            xor a
            ld (pri_on), a
            jp pen_update
pc_pen:
            call pic_byte
            ld (pat_code), a
pc_none:
            ret

; F4 / F5: corners. Each parameter moves the pen one way, then the other.
pc_ycorner:
            xor a
            jp pc_corner
pc_xcorner:
            ld a, 1
pc_corner:
            ld (cn_horiz), a
            call pic_coords
            ret nc
            call set_pos
            call plot
cn_loop:
            call pic_param
            ret nc
            ld b, a
            ld a, (cn_horiz)
            or a
            jp z, cn_vert
            ld a, b                 ; across to x = B
            ld (lx2), a
            xor a
            ld (lx2 + 1), a
            ld hl, (pos_y)
            ld (ly2), hl
            jp cn_draw
cn_vert:
            ld a, b                 ; down (or up) to y = B
            ld (ly2), a
            xor a
            ld (ly2 + 1), a
            ld hl, (pos_x)
            ld (lx2), hl
cn_draw:
            call line_to
            ld a, (cn_horiz)
            xor 1
            ld (cn_horiz), a
            jp cn_loop

; F6: lines from point to point
pc_lines:
            call pic_coords
            ret nc
            call set_pos
            call plot
ln_loop:
            call pic_coords
            ret nc
            ld l, b
            ld h, 0
            ld (lx2), hl
            ld l, c
            ld (ly2), hl
            call line_to
            jp ln_loop

; F7: short steps of -7..+7 each way (the pen's position can leave the
; picture: lines are clipped, the position isn't)
pc_short:
            call pic_coords
            ret nc
            call set_pos
            call plot
sh_loop:
            call pic_param
            ret nc
            ld c, a
            rrca                    ; dx: the high nibble
            rrca
            rrca
            rrca
            call nibble
            ld hl, (pos_x)
            add hl, de
            ld (lx2), hl
            ld a, c                 ; dy: the low nibble
            call nibble
            ld hl, (pos_y)
            add hl, de
            ld (ly2), hl
            call line_to
            jp sh_loop

; DE = the low nibble of A as -7..+7 (bit 3 the sign)
nibble:
            ld e, a
            and 7
            bit 3, e
            ld e, a
            ld d, 0
            ret z
            xor a
            sub e
            ld e, a
            ld d, $FF
            ret

; F8: flood fills
pc_fill:
            call pic_coords
            ret nc
            call fill
            jp pc_fill

; FA: pen plots
pc_plot:
            ld a, (pat_code)
            and $20
            jp z, pp_xy
            call pic_param
            ret nc
            ld (pat_num), a
pp_xy:
            call pic_coords
            ret nc
            call brush
            jp pc_plot

; the pen's position (pos_x, pos_y: words) from B, C
set_pos:
            ld l, b
            ld h, 0
            ld (pos_x), hl
            ld l, c
            ld (pos_y), hl
            ret

; ------------------------------------------------------------------ plotting

; plot_keep / plot_new from what's on: a pixel becomes (pixel & keep) | new
pen_update:
            ld b, $FF               ; keep
            ld c, 0                 ; new
            ld a, (vis_on)
            or a
            jp z, pu_pri
            ld b, $F0
            ld a, (vis_col)
            ld c, a
pu_pri:
            ld a, (pri_on)
            or a
            jp z, pu_fill
            ld a, b
            and $0F
            ld b, a
            ld a, (pri_col)
            rlca
            rlca
            rlca
            rlca
            or c
            ld c, a
pu_fill:
            ld a, b
            ld (plot_keep), a
            ld (fl_keep + 1), a
            ld (lt_keep + 1), a
            ld a, c
            ld (plot_new), a
            ld (fl_new + 1), a
            ld (lt_new + 1), a
            ; what a fill spreads over: (pixel & fill_mask) = fill_val
            ; (fill_mask 0: no fill)
            xor a
            ld (fill_mask), a
            ld a, (vis_on)
            or a
            jp z, pu_pri_only
            ld a, (vis_col)         ; visual on (priority on or not): white pixels,
            cp 15                   ; unless filling with white
            ret z
            ld a, $0F
            ld (fill_mask), a
            ld (fill_val), a
            ret
pu_pri_only:
            ld a, (pri_on)
            or a
            ret z
            ld a, (pri_col)         ; priority alone: priority 4, unless filling with 4
            cp 4
            ret z
            ld a, $F0
            ld (fill_mask), a
            ld a, $40
            ld (fill_val), a
            ret

; the pixel at B = x, C = y (nothing outside the picture). Keeps BC.
plot:
            ld a, b
            cp BUF_W
            ret nc
            ld a, c
            cp BUF_H
            ret nc
            call buf_addr
; the pixel at HL. Keeps BC, DE, HL.
plot_hl:
            ld a, (plot_keep)
            and (hl)
            push bc
            ld b, a
            ld a, (plot_new)
            or b
            ld (hl), a
            pop bc
            ret

; HL = BUF's address of B = x, C = y. Keeps BC, DE.
buf_addr:
            push de
            ld l, c
            ld h, 0
            add hl, hl
            ld de, row_tab
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            ld e, b
            ld d, 0
            add hl, de
            pop de
            ret

; row_tab: BUF's address of each row
make_rows:
            ld hl, BUF
            ld de, row_tab
            ld b, BUF_H
mr_loop:
            ex de, hl
            ld (hl), e
            inc hl
            ld (hl), d
            inc hl
            ex de, hl
            push bc
            ld bc, BUF_W
            add hl, bc
            pop bc
            djnz mr_loop
            ret

; ------------------------------------------------------------------ lines

; a line from (pos_x, pos_y) to (lx2, ly2), which then becomes the pen's
; position. The ends are clipped to the picture first, and the steps are
; the PC's own (not quite Bresenham's).
line_to:
            ld hl, (pos_x)
            ld a, BUF_W - 1
            call clip
            ld (ln_x), a
            ld hl, (pos_y)
            ld a, BUF_H - 1
            call clip
            ld (ln_y), a
            ld hl, (lx2)
            ld (pos_x), hl
            ld a, BUF_W - 1
            call clip
            ld (ln_x2), a
            ld hl, (ly2)
            ld (pos_y), hl
            ld a, BUF_H - 1
            call clip
            ld (ln_y2), a
            ; dx, sx
            ld a, (ln_x)
            ld b, a
            ld a, (ln_x2)
            sub b
            ld c, 1
            jp nc, lt_gotdx
            neg
            ld c, -1
lt_gotdx:
            ld (ln_dx), a
            ld a, c
            ld (ln_sx), a
            ; dy, sy
            ld a, (ln_y)
            ld b, a
            ld a, (ln_y2)
            sub b
            ld c, 1
            jp nc, lt_gotdy
            neg
            ld c, -1
lt_gotdy:
            ld (ln_dy), a
            ld a, c
            ld (ln_sy), a
            ; (straight lines, which the PC draws on their own, come out the
            ; same from the steps below)
            ld a, (ln_dx)
            ld b, a
            ld a, (ln_dy)
            cp b
            jp z, lt_x_major        ; dy > dx: down is the long way
            jp c, lt_x_major
            ld (ln_n), a            ; n = det = dy, ex = dy / 2, ey = 0
            ld (ln_det), a
            srl a
            ld (ln_ex), a
            xor a
            ld (ln_ey), a
            jp lt_start
lt_x_major:
            ld a, b                 ; n = det = dx, ex = 0, ey = dx / 2
            ld (ln_n), a
            ld (ln_det), a
            srl a
            ld (ln_ey), a
            xor a
            ld (ln_ex), a
lt_start:
            ; the loop below keeps its steps in its own instructions:
            ; dx and dy in the ADDs, the row step in the LD DE, and the
            ; column step as INC HL or DEC HL
            ld a, (ln_dx)
            ld (lt_adx + 1), a
            ld a, (ln_dy)
            ld (lt_ady + 1), a
            ld a, (ln_sx)           ; +1: INC HL (23h), -1: DEC HL (2Bh)
            rla
            ld a, $23
            jp nc, lt_sx
            ld a, $2B
lt_sx:
            ld (lt_xstep), a
            ld hl, BUF_W
            ld a, (ln_sy)
            or a
            jp p, lt_sy
            ld hl, -BUF_W
lt_sy:
            ld (lt_row + 1), hl
            ld a, (ln_x)            ; HL = the first pixel's address
            ld b, a
            ld a, (ln_y)
            ld c, a
            call buf_addr
            call plot_hl
            ld a, (ln_n)
            or a
            ret z
            ld b, a                 ; B = the steps, C = ey, D = ex, E = det
            ld a, (ln_ey)
            ld c, a
            ld a, (ln_ex)
            ld d, a
            ld a, (ln_det)
            ld e, a
lt_loop:
            ld a, c                 ; ey += dy; past det: a row down (or up)
lt_ady:      add a, 0
            jp c, lt_ystep
            cp e
            jp c, lt_ykeep
lt_ystep:
            sub e
            push de
lt_row:     ld de, 0
            add hl, de
            pop de
lt_ykeep:
            ld c, a
            ld a, d                 ; ex += dx; past det: a column across
lt_adx:      add a, 0
            jp c, lt_xstep_
            cp e
            jp c, lt_xkeep
lt_xstep_:
            sub e
lt_xstep:   inc hl
lt_xkeep:
            ld d, a
            ld a, (hl)              ; the pixel (plot_keep and plot_new, set by pen_update)
lt_keep:    and $FF
lt_new:     or 0
            ld (hl), a
            djnz lt_loop
            ret

; A = HL (signed) clipped to 0..A
clip:
            bit 7, h
            jp nz, clip_0
            ld c, a
            ld a, h
            or a
            ld a, c
            ret nz
            ld a, l
            cp c
            ret c
            ld a, c
            ret
clip_0:
            xor a
            ret

; ------------------------------------------------------------------ the flood fill

; fill from B = x, C = y: every pixel joined to it (up, down, left, right)
; that the fill spreads over (fill_mask, fill_val). A run along the row is
; filled at once, then the rows above and below it get a seed at the start
; of each stretch the fill can spread to. The order differs from the PC's,
; but a fill reaches the same pixels whatever the order.
fill:
            ld a, (fill_mask)
            or a
            ret z
            nextreg $57, FILL_PAGE  ; the seeds' own page (the picture's comes back at the end)
            ld hl, FILL_STACK
            ld (fs_ptr), hl
            call fs_push
fl_next:
            ld hl, (fs_ptr)         ; the next seed
            ld de, FILL_STACK
            or a
            sbc hl, de
            jp z, fl_done
            add hl, de
            dec hl
            ld c, (hl)
            dec hl
            ld b, (hl)
            ld (fs_ptr), hl
            call buf_addr
            ld a, (fill_mask)
            ld d, a
            ld a, (fill_val)
            ld e, a
            ld a, (hl)
            and d
            cp e
            jp nz, fl_next
fl_left:
            ld a, b                 ; back to the left end of the run
            or a
            jp z, fl_paint
            dec hl
            ld a, (hl)
            and d
            cp e
            jp nz, fl_left_end
            dec b
            jp fl_left
fl_left_end:
            inc hl
fl_paint:
            ld (fl_addr), hl
            ld a, b
            ld (fl_x), a
            ld a, c
            ld (fl_y), a
            ld a, BUF_W             ; B = the columns left to the right edge
            sub b
            ld b, a
            ld (fl_room), a
fl_paint_loop:
            ld a, (hl)
            and d
            cp e
            jp nz, fl_painted
            ld a, (hl)
fl_keep:    and $FF                 ; (plot_keep and plot_new, set by pen_update)
fl_new:     or 0
            ld (hl), a
            inc hl
            djnz fl_paint_loop
fl_painted:
            ld a, (fl_room)         ; C = the run's length
            sub b
            ld (fl_len), a
            ld a, (fl_y)            ; the row above
            or a
            jp z, fl_below
            dec a
            ld (fl_ty), a
            ld hl, (fl_addr)
            push de
            ld de, -BUF_W
            add hl, de
            pop de
            call fl_row
fl_below:
            ld a, (fl_y)            ; the row below
            cp BUF_H - 1
            jp z, fl_next
            inc a
            ld (fl_ty), a
            ld hl, (fl_addr)
            push de
            ld de, BUF_W
            add hl, de
            pop de
            call fl_row
            jp fl_next

fl_done:
            ld a, (pb_page)
            nextreg $57, a
            ret

; a seed (x, fl_ty) at the start of each stretch the fill can spread to in
; the run's length (fl_len) of the row at HL, from x = fl_x
fl_row:
            ld a, (fl_x)
            ld b, a
            ld a, (fl_len)
            ld c, a
fr_skip:
            ld a, (hl)
            and d
            cp e
            jp z, fr_seed
            inc hl
            inc b
            dec c
            jp nz, fr_skip
            ret
fr_seed:
            push bc
            ld a, (fl_ty)
            ld c, a
            call fs_push
            pop bc
fr_in:
            inc hl
            inc b
            dec c
            ret z
            ld a, (hl)
            and d
            cp e
            jp z, fr_in
            jp fr_skip

; push the seed (B, C); a full stack loses it (and says so in fill_lost)
fs_push:
            push hl
            ld hl, (fs_ptr)
            ld a, h
            cp FILL_END_H
            jp z, fp_full
            ld (hl), b
            inc hl
            ld (hl), c
            inc hl
            ld (fs_ptr), hl
            pop hl
            ret
fp_full:
            ld a, 1
            ld (fill_lost), a
            pop hl
            ret

; ------------------------------------------------------------------ the pen

; a pen plot at B = x, C = y (AGI 6663h): a circle or square, sizes 0-7,
; solid or splattered
brush:
            ld a, (pat_code)
            and 7
            ld (br_size), a
            ld e, a                 ; its shape: pen_tab + 2 * size * size
            ld d, 0
            ld hl, pen_offs
            add hl, de
            ld e, (hl)
            ld hl, pen_tab
            add hl, de
            ld (br_row), hl
            ; left: (clamp(2x - size, 0, 320 - 2 size)) / 2
            ld l, b
            ld h, 0
            add hl, hl
            ld a, (br_size)
            ld e, a
            ld d, 0
            or a
            sbc hl, de
            jp nc, br_x1
            ld hl, 0
br_x1:
            push hl
            ld hl, 320
            or a
            sbc hl, de
            sbc hl, de              ; (no borrow: 2 size is at most 14)
            ex de, hl               ; DE = 320 - 2 size
            pop hl
            push hl
            or a
            sbc hl, de
            pop hl
            jp c, br_x2
            ex de, hl
br_x2:
            srl h
            rr l
            ld a, l
            ld (br_x), a
            ; top: clamp(y - size, 0, 167 - 2 size)
            ld a, (br_size)
            ld e, a
            ld a, c
            sub e
            jp nc, br_y1
            xor a
br_y1:
            ld d, a
            ld a, 167
            sub e
            sub e
            cp d
            jp c, br_y2
            ld a, d
br_y2:
            ld (br_y), a
            ld a, (pat_num)
            or 1
            ld (br_t), a
            ld a, (br_size)         ; 2 size + 1 rows
            add a, a
            inc a
            ld (br_rows), a
br_row_loop:
            ld hl, (br_row)
            ld e, (hl)
            inc hl
            ld d, (hl)
            inc hl
            ld (br_row), hl
            ld a, (br_x)
            ld b, a
            ld a, (br_y)
            ld c, a
            ld a, (br_size)         ; size + 1 dots a row, every other bit from bit 15
            inc a
br_dot:
            push af
            ld a, (pat_code)
            and $10
            jp nz, br_in
            bit 7, d
            jp z, br_skip
br_in:
            ld a, (pat_code)
            and $20
            jp z, br_plot
            ld a, (br_t)            ; splatter: shift right, XOR B8h if a 1 fell out
            srl a
            jp nc, br_t1
            xor $B8
br_t1:
            ld (br_t), a
            and 3
            cp 2
            jp nz, br_skip
br_plot:
            call plot
br_skip:
            inc b
            sla e
            rl d
            sla e
            rl d
            pop af
            dec a
            jp nz, br_dot
            ld a, (br_y)
            inc a
            ld (br_y), a
            ld a, (br_rows)
            dec a
            ld (br_rows), a
            jp nz, br_row_loop
            ret

; ------------------------------------------------------------------ to the screen

; BUF onto Layer 2 (the picture's rows of the PC's screen), each pixel two
; columns wide: A = 0 the visual screen, 1 the priority screen
buf_show:
            ld (bs_pri), a
            ld hl, 0
            ld (bs_col), hl
            ld hl, BUF
bs_column:
            push hl
            ld hl, (bs_col)
            call l2_column
            pop hl
            ld d, a
            ld e, PIC_TOP
            push hl
            ld bc, BUF_W
            ld a, (bs_pri)
            or a
            jp nz, bs_pri_rows
            ld a, BUF_H
bs_vis:
            ex af, af'
            ld a, (hl)
            and $0F
            ld (de), a
            inc d
            ld (de), a
            dec d
            inc e
            add hl, bc
            ex af, af'
            dec a
            jp nz, bs_vis
            jp bs_next
bs_pri_rows:
            ld a, BUF_H
bs_pri_row:
            ex af, af'
            ld a, (hl)
            rrca
            rrca
            rrca
            rrca
            and $0F
            ld (de), a
            inc d
            ld (de), a
            dec d
            inc e
            add hl, bc
            ex af, af'
            dec a
            jp nz, bs_pri_row
bs_next:
            pop hl
            inc hl
            push hl
            ld hl, (bs_col)
            inc hl
            inc hl
            ld (bs_col), hl
            pop hl
            ld a, (bs_col)
            cp 320 & $FF
            jp nz, bs_column
            ld a, (bs_col + 1)
            cp 320 >> 8
            jp nz, bs_column
            ret

; the picture on the screen (show.pic)
show_picture:
            xor a
            jp sp_show
; the priority screen instead (show.pri.screen)
show_pri_picture:
            ld a, 1
sp_show:
            call buf_in
            call buf_show
            jp buf_out

; a box of the buffer onto the screen (its colours): B = x, C = y (a top
; row past the bottom wraps round, as the PC's rows do), D = the width,
; E = the height
show_rect:
            call buf_in
            call sr_body
            jp buf_out
sr_body:
            ld a, d
            or a
            ret z
            ld a, e
            or a
            ret z
            ld a, c
            cp BUF_H
            jp c, sr_top_in
            add a, e                ; (wrapped: only the rows past 255)
            ret nc
            ret z
            ld e, a
            ld c, 0
sr_top_in:
            ld a, c                 ; not past the bottom
            add a, e
            jp c, sr_cut
            cp BUF_H + 1
            jp c, sr_h_ok
sr_cut:
            ld a, BUF_H
            sub c
            ld e, a
sr_h_ok:
            ld a, b                 ; nor the right
            cp BUF_W
            ret nc
            add a, d
            jp c, sr_wcut
            cp BUF_W + 1
            jp c, sr_w_ok
sr_wcut:
            ld a, BUF_W
            sub b
            ld d, a
sr_w_ok:
            ld a, e
            ld (sr_h), a
            ld a, d
            ld (sr_w), a
            ld a, c
            add a, PIC_TOP
            ld (sr_row), a
            call buf_addr           ; HL: the first column's top
            ld a, b
            ld (sr_x), a
sr_column:
            push hl
            ld a, (sr_x)            ; Layer 2's column 2x
            ld l, a
            ld h, 0
            add hl, hl
            call l2_column
            ld d, a
            ld a, (sr_row)
            ld e, a
            pop hl
            push hl
            ld bc, BUF_W
            ld a, (sr_h)            ; (the palette shows priority << 4 | colour as
            srl a                   ; the colour, so no masking)
            jp nc, sr_pairs
            ex af, af'              ; an odd one first
            ld a, (hl)
            ld (de), a
            inc d
            ld (de), a
            dec d
            inc e
            add hl, bc
            ex af, af'
sr_pairs:
            or a
            jp z, sr_col_done
sr_px:
            ex af, af'              ; two rows at a time
            ld a, (hl)
            ld (de), a
            inc d
            ld (de), a
            add hl, bc
            inc e
            ld a, (hl)
            ld (de), a
            dec d
            ld (de), a
            add hl, bc
            inc e
            ex af, af'
            dec a
            jp nz, sr_px
sr_col_done:
            pop hl
            inc hl
            ld a, (sr_x)
            inc a
            ld (sr_x), a
            ld a, (sr_w)
            dec a
            ld (sr_w), a
            jp nz, sr_column
            ret

sr_x:       db 0
sr_w:       db 0
sr_h:       db 0
sr_row:     db 0

; ------------------------------------------------------------------ the variables

pd_num:     db 0
vis_on:     db 0
pri_on:     db 0
vis_col:    db 15
pri_col:    db 4
pat_code:   db 0
pat_num:    db 0
plot_keep:  db $FF
plot_new:   db 0
fill_mask:  db 0
fill_val:   db 0
fill_lost:  db 0
fs_ptr:     dw 0
fl_addr:    dw 0
fl_x:       db 0
fl_y:       db 0
fl_ty:      db 0
fl_room:    db 0
fl_len:     db 0
cn_horiz:   db 0
pos_x:      dw 0
pos_y:      dw 0
lx2:        dw 0
ly2:        dw 0
ln_x:       db 0
ln_y:       db 0
ln_x2:      db 0
ln_y2:      db 0
ln_dx:      db 0
ln_dy:      db 0
ln_sx:      db 0
ln_sy:      db 0
ln_n:       db 0
ln_det:     db 0
ln_ex:      db 0
ln_ey:      db 0
br_size:    db 0
br_row:     dw 0
br_x:       db 0
br_y:       db 0
br_t:       db 0
br_rows:    db 0
bs_pri:     db 0
bs_col:     dw 0
row_tab:    ds BUF_H * 2
pen_tab:    ds 128                  ; INDEX's file 2: sizes 0-7, 2 size + 1 rows of 16 bits each
pen_offs:   db 0, 2, 8, 18, 32, 50, 72, 98      ; where each size starts (2 size squared)
