; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; view.asm: the views (the game's sprites): their loops and cels, and
; drawing a cel into the screen buffer. (Original_IBM/docs/GRAPHICS.md has
; the format; test/run_nex.py checks every cel against extract_graphics.py.)
;
;   view:  +2 the loops, +3 a description's offset (0: none), +5 each
;          loop's offset (words)
;   loop:  +0 the cels, +1 each cel's offset from the loop (words)
;   cel:   +0 width, +1 height, +2 bits 0-3 the see-through colour, bit 7
;          mirrored, bits 4-6 the loop the data was drawn for; then each
;          row as runs (colour in the high nibble, length in the low), a 0
;          ending the row (the rest of it is see-through)
;
; A mirrored cel is shared by two loops (walking left and right). Drawn for
; a loop other than the one in bits 4-6, it is flipped left to right. (The
; PC flips the data where it lies and notes it; drawing it flipped is the
; same on the screen.)

; A = view number: open it. Carry if there's none. view_loops = its loops.
view_open:
            ld (vw_num), a
            ld e, T_VIEW
            call res_find
            ret c
            ld de, 2
            call res_seek
            call res_byte
            ld (view_loops), a
            or a
            ret

; A = loop (of the open view): cel_count = its cels
loop_open:
            ld (vw_loop), a
            add a, a                ; its offset at 5 + 2 * loop
            add a, 5
            ld e, a
            ld d, 0
            call res_seek
            call res_word
            ld (vw_loop_ofs), de
            call res_seek
            call res_byte
            ld (cel_count), a
            ret

; A = cel (of the open loop): cel_w, cel_h, cel_key, cel_flip, and the
; reading at its rows
cel_open:
            ld (vw_cel), a
            add a, a                ; its offset from the loop at loop + 1 + 2 * cel
            ld e, a
            ld d, 0
            ld hl, (vw_loop_ofs)
            add hl, de
            inc hl
            ex de, hl
            call res_seek
            call res_word
            ld hl, (vw_loop_ofs)
            add hl, de
            ex de, hl
            call res_seek

; the cel's head (at the reading): cel_w, cel_h, cel_key, cel_flip (vw_loop:
; the loop it's drawn for)
cel_head:
            call res_byte
            ld (cel_w), a
            call res_byte
            ld (cel_h), a
            call res_byte
            ld b, a
            and $0F
            ld (cel_key), a
            xor a                   ; flipped: mirrored, and drawn for another loop
            bit 7, b
            jp z, co_flip
            ld a, b
            rrca
            rrca
            rrca
            rrca
            and 7
            ld c, a
            ld a, (vw_loop)
            cp c
            ld a, 0
            jp z, co_flip
            inc a
co_flip:
            ld (cel_flip), a
            ret

; the open cel into BUF with its top left at B = x, C = y: each pixel that
; isn't see-through gets the cel's colour (the priority is left alone).
; Rows below the picture are left out.
cel_draw:
            ld a, (cel_h)
            or a
            ret z
            ld (cd_rows), a
cd_row:
            ld a, c
            cp BUF_H
            ret nc
            push bc
            call buf_addr
            ld (cd_addr), hl
            ; the row, decoded: see-through, then the runs (clipped to the width)
            ld hl, cel_row
            ld a, (cel_key)
            ld (hl), a
            ld de, cel_row + 1
            push bc
            ld bc, 159
            ldir
            pop bc
            ld de, cel_row          ; DE: where the next run goes, C: the pixels left
            ld a, (cel_w)
            ld c, a
cd_run:
            call res_byte
            or a
            jp z, cd_put
            ld b, a
            and $0F
            jp z, cd_run            ; (a run of none)
            ld l, a
            ld a, b
            rrca
            rrca
            rrca
            rrca
            and $0F
            ld b, l
cd_px:
            inc c                   ; (C = 0: past the width; nothing more is kept)
            dec c
            jp z, cd_run_past
            ld (de), a
            inc de
            dec c
cd_run_past:
            djnz cd_px
            jp cd_run
cd_put:
            ; the row onto BUF, flipped if need be
            ld hl, (cd_addr)
            ld a, (cel_w)
            or a
            jp z, cd_next
            ld b, a
            ld a, (cel_key)
            ld c, a
            ld a, (cel_flip)
            or a
            jp nz, cd_flipped
            ld de, cel_row
cd_fwd:
            ld a, (de)
            cp c
            jp z, cd_fwd_skip
            push bc
            ld b, a
            ld a, (hl)
            and $F0
            or b
            ld (hl), a
            pop bc
cd_fwd_skip:
            inc de
            inc hl
            djnz cd_fwd
            jp cd_next
cd_flipped:
            ld e, b                 ; from the row's right end
            ld d, 0
            push hl
            ld hl, cel_row - 1
            add hl, de
            ex de, hl
            pop hl
cd_back:
            ld a, (de)
            cp c
            jp z, cd_back_skip
            push bc
            ld b, a
            ld a, (hl)
            and $F0
            or b
            ld (hl), a
            pop bc
cd_back_skip:
            dec de
            inc hl
            djnz cd_back
cd_next:
            pop bc
            inc c
            ld a, (cd_rows)
            dec a
            ld (cd_rows), a
            jp nz, cd_row
            ret

; the open cel's next row into cel_row (cel_w pixels, the see-through
; colour where it draws nothing), flipped if need be
cel_decode:
            ld hl, cel_row          ; the row's width of the key colour
            ld a, (cel_key)
            ld (hl), a
            ld a, (cel_w)
            cp 2
            jp c, cdc_keyed
            dec a
            ld c, a
            ld b, 0
            ld de, cel_row + 1
            ldir
cdc_keyed:
            ld de, cel_row
            ld a, (cel_w)
            ld c, a
            ld hl, (pb_ptr)         ; (read here rather than by res_byte: quicker)
cdc_run:
            ld a, (hl)
            inc l
            jp nz, cdc_got
            inc h
            call z, cdc_page
cdc_got:
            or a
            jp z, cdc_end
            ld b, a
            and $0F
            jp z, cdc_run
            push hl
            ld l, a
            ld a, b
            rrca
            rrca
            rrca
            rrca
            and $0F
            ld b, l
            pop hl
cdc_px:
            inc c
            dec c
            jp z, cdc_past
            ld (de), a
            inc de
            dec c
cdc_past:
            djnz cdc_px
            jp cdc_run
cdc_page:                           ; past FFFFh: the resource's next page
            push af                 ; (A: the byte, read before the page ended)
            ld h, WINDOW >> 8
            ld a, (pb_page)
            inc a
            ld (pb_page), a
            nextreg $57, a
            pop af
            ret
cdc_end:
            ld (pb_ptr), hl
cdc_flip:
            ld a, (cel_flip)
            or a
            ret z
            ld a, (cel_w)           ; the row back to front
            srl a
            ret z
            ld b, a
            ld hl, cel_row
            ld a, (cel_w)
            ld e, a
            ld d, 0
            ex de, hl
            ld hl, cel_row - 1
            add hl, de
            ld de, cel_row
cdc_swap:
            ld a, (de)
            ld c, (hl)
            ld (hl), a
            ld a, c
            ld (de), a
            inc de
            dec hl
            djnz cdc_swap
            ret

vw_num:     db 0
vw_loop:    db 0
vw_cel:     db 0
vw_loop_ofs: dw 0
view_loops: db 0
cel_count:  db 0
cel_w:      db 0
cel_h:      db 0
cel_key:    db 0
cel_flip:   db 0
cd_rows:    db 0
cd_addr:    dw 0
cel_row:    ds 160
