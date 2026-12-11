; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; resource.asm: finding a resource in RES.BIN (by INDEX.BIN) and reading it
; a byte at a time through slot 7 (WINDOW), moving on to the next page as
; it goes. res_seek jumps to any offset in it, for the views' (and later
; the logics') tables of offsets.

; E = the type, A = the number: finds it in INDEX.BIN and maps its first
; page at WINDOW, ready for res_byte to read from its start. Carry if
; there's none.
res_find:
            ld l, a
            ld h, 0
            ld c, l                 ; HL = A * 5
            ld b, h
            add hl, hl
            add hl, hl
            add hl, bc
            ld a, e                 ; + type * 1280
            add a, a
            add a, a
            add a, e
            add a, h
            ld h, a
            ld bc, WINDOW + IX_TABLES
            add hl, bc
            nextreg $57, IDX_PAGE
            ld a, (hl)
            cp $FF
            scf
            ret z
            add a, RES_PAGE
            ld (pb_page), a
            inc hl
            ld e, (hl)
            inc hl
            ld a, (hl)
            add a, WINDOW >> 8
            ld d, a
            ld (pb_ptr), de
            inc hl
            ld e, (hl)
            inc hl
            ld d, (hl)
            ld (pb_left), de
            xor a
            ld (pb_back), a
            ld a, (pb_page)
            ld (res_page0), a
            nextreg $57, a
            ld hl, (pb_ptr)
            ld (res_ptr0), hl
            ld hl, (pb_left)
            ld (res_len), hl
            or a
            ret

; A = the resource's next byte (FFh once it has run out). Keeps BC, DE, HL.
res_byte:
pic_byte:
            ld a, (pb_back)         ; one given back by pic_param?
            or a
            jp z, pb_read
            xor a
            ld (pb_back), a
            ld a, (pb_backed)
            ret
pb_read:
            push hl
            ld hl, (pb_left)
            ld a, h
            or l
            jp z, pb_end
            dec hl
            ld (pb_left), hl
            ld hl, (pb_ptr)
            ld a, (hl)
            inc hl
            ld (pb_ptr), hl
            push af
            ld a, h
            or a
            jp nz, pb_done
            ld h, WINDOW >> 8       ; past FFFFh: the resource's next page
            ld (pb_ptr), hl
            ld a, (pb_page)
            inc a
            ld (pb_page), a
            nextreg $57, a
pb_done:
            pop af
            pop hl
            ret
pb_end:
            pop hl
            ld a, $FF
            ret

; DE = an offset in the resource res_find found: the next res_byte reads
; from there. Keeps BC.
res_seek:
            xor a
            ld (pb_back), a
            ld hl, (res_len)        ; what's left from there
            or a
            sbc hl, de
            jp nc, rs_left
            ld hl, 0
rs_left:
            ld (pb_left), hl
            ld hl, (res_ptr0)       ; where: its first byte (E000h + offset) + DE
            ld a, h
            sub WINDOW >> 8
            ld h, a
            add hl, de              ; (an offset from the first page's start)
            ld a, h
            rlca
            rlca
            rlca
            and 7                   ; the pages on
            push bc
            ld b, a
            ld a, (res_page0)
            add a, b
            pop bc
            ld (pb_page), a
            nextreg $57, a
            ld a, h
            and $1F
            add a, WINDOW >> 8
            ld h, a
            ld (pb_ptr), hl
            ret

; DE = the next two bytes (little-endian). Keeps BC, HL.
res_word:
            call res_byte
            ld e, a
            call res_byte
            ld d, a
            ret

pb_page:    db 0
pb_ptr:     dw 0
pb_left:    dw 0
pb_back:    db 0
pb_backed:  db 0
res_page0:  db 0
res_ptr0:   dw 0
res_len:    dw 0
