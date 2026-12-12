; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; screen.asm: Layer 2 (320x256, 8 bits a pixel), its colours, boxes and letters.
;
; Layer 2 at 320x256 is kept a column at a time: column x is 256 bytes, one
; per row, so an 8K page holds 32 columns (page L2_PAGE + x / 32, offset
; (x mod 32) * 256 + y). Through slot 7 that is E000h + (x mod 32) * 256 + y:
; H picks the column and L the row.

; ------------------------------------------------------------------ the colours

; Layer 2's first palette: the 16 EGA colours at 0-15. The EGA's levels
; (00h, 55h, AAh, FFh) become the Next's 3-bit levels 0, 2, 5, 7.
set_palette:
            nextreg $43, $10      ; Layer 2's first palette, auto-increment
            nextreg $40, 0
            ld c, 16                ; all 256: colour N is ega_pal's N mod 16, so a
sp_again:                           ; buffer byte (priority << 4 | colour) can go
            ld hl, ega_pal          ; straight to the screen
            ld b, 32
sp_loop:
            ld a, (hl)
            nextreg $44, a
            inc hl
            djnz sp_loop
            dec c
            jp nz, sp_again
            ret

; RRRGGGBB, then the blue's lowest bit (9-bit colours). The EGA's levels
; 0, 55h, AAh, FFh are 0, 3, 4, 7 here: Brett picked these on a real Next
; (2026-12-11) over 0, 2, 5, 7, whose reds were too strong.
ega_pal:
            db %00000000, 0         ;  0 black
            db %00000010, 0         ;  1 blue          (0, 0, 4)
            db %00010000, 0         ;  2 green         (0, 4, 0)
            db %00010010, 0         ;  3 cyan          (0, 4, 4)
            db %10000000, 0         ;  4 red           (4, 0, 0)
            db %10000010, 0         ;  5 magenta       (4, 0, 4)
            db %10001100, 0         ;  6 brown         (4, 3, 0)
            db %10010010, 0         ;  7 light grey    (4, 4, 4)
            db %01101101, 1         ;  8 dark grey     (3, 3, 3)
            db %01101111, 1         ;  9 light blue    (3, 3, 7)
            db %01111101, 1         ; 10 light green   (3, 7, 3)
            db %01111111, 1         ; 11 light cyan    (3, 7, 7)
            db %11101101, 1         ; 12 light red     (7, 3, 3)
            db %11101111, 1         ; 13 light magenta (7, 3, 7)
            db %11111101, 1         ; 14 yellow        (7, 7, 3)
            db %11111111, 1         ; 15 white         (7, 7, 7)

; ------------------------------------------------------------------ boxes

; all of Layer 2 to colour 0
cls:
            ld b, 10
            ld a, L2_PAGE
cls_page:
            push bc
            push af
            nextreg $57, a
            ld hl, WINDOW
            ld de, WINDOW + 1
            ld bc, $1FFF
            ld (hl), 0
            ldir
            pop af
            inc a
            pop bc
            djnz cls_page
            ret

; slot 7 to the Layer 2 page holding column HL (0-319); A = (x mod 32) + E0h
; (the column's address's high byte)
l2_column:
            ld a, l
            rlca
            rlca
            rlca
            and 7
            ld c, a
            ld a, h
            add a, a
            add a, a
            add a, a
            or c
            add a, L2_PAGE
            nextreg $57, a
            ld a, l
            and 31
            add a, WINDOW >> 8
            ret

; a box: HL = left column, BC = its width, E = top row, D = its height
; (0: 256), A = the colour
fill_rect:
            ld (fr_colour), a
fr_column:
            push bc
            push hl
            push de
            call l2_column
            ld h, a
            ld l, e
            ld b, d
            ld a, (fr_colour)
fr_row:
            ld (hl), a
            inc l
            djnz fr_row
            pop de
            pop hl
            pop bc
            inc hl
            dec bc
            ld a, b
            or c
            jp nz, fr_column
            ret

fr_colour:  db 0

; ------------------------------------------------------------------ letters (8x8: the IBM font's, or the Next ROM's)

; the text at HL (0 ends it) from column (tx_x), row (tx_y), in (tx_fg) on (tx_bg)
print:
            ld a, (hl)
            or a
            ret z
            push hl
            call draw_char
            pop hl
            inc hl
            jp print

; letter A (0-127) at (tx_x, tx_y); tx_x moves on 8 (a multiple of 8).
draw_char:
            ld de, font
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, de
            ld (dc_glyph), hl
            ld a, (tx_fg)
            ld (dc_fg), a
            ld a, (tx_bg)
            ld (dc_bg), a
            ld a, (tx_grey)         ; greyed (a menu item that's off: AGI 2C46h):
            or a                    ; dotted, white on black
            call nz, dc_greyed
            ld hl, (tx_x)
            call l2_column
            ld d, a
            ld a, (tx_y)
            ld e, a
            ld c, $80              ; the letter's column, as a bit
dc_column:
            ld hl, (dc_glyph)
            push de
            ld b, 8
dc_row:
            ld a, (hl)
            and c
            ld a, (dc_fg)
            jp nz, dc_set
            ld a, (dc_bg)
dc_set:
            ld (de), a
            inc e
            inc hl
            djnz dc_row
            pop de
            inc d
            srl c
            jp nz, dc_column
            ld hl, (tx_x)
            ld de, 8
            add hl, de
            ld (tx_x), hl
            ret

; HL as a number (no leading zeros) at (tx_x, tx_y)
print_num:
            ld de, num_buf + 5
            xor a
            ld (de), a
pn_digit:
            push de
            ld c, 10                ; HL = HL / 10, A = the remainder
            xor a
            ld b, 16
pn_div:
            add hl, hl
            rla
            cp c
            jp c, pn_keep
            sub c
            inc l
pn_keep:
            djnz pn_div
            pop de
            dec de
            add a, '0'
            ld (de), a
            ld a, h
            or l
            jp nz, pn_digit
            ex de, hl
            jp print

; the text at DE at column HL, row A (Layer 2's), in (tx_fg) on (tx_bg)
print_at:
            ld (tx_x), hl
            ld (tx_y), a
            ex de, hl
            jp print

; letters 24-27 as the IBM font has them: arrows up, down, right, left
; (for when the Next's ROM letters stand in: it has none)
arrows:
            db %00000000, %00010000, %00111000, %01111100, %00010000, %00010000, %00010000, %00000000
            db %00000000, %00010000, %00010000, %00010000, %01111100, %00111000, %00010000, %00000000
            db %00000000, %00001000, %00001100, %01111110, %00001100, %00001000, %00000000, %00000000
            db %00000000, %00010000, %00110000, %01111110, %00110000, %00010000, %00000000, %00000000

dc_greyed:
            ld a, (dc_fg)           ; black on white: the letter's dots the other way
            or a
            jp nz, dg_plain
            ld a, (dc_bg)
            cp C_WHITE
            jp nz, dg_plain
            ld a, $FF
            jp dg_go
dg_plain:
            xor a
dg_go:
            ld c, a
            ld hl, (dc_glyph)
            ld de, dc_grey
            ld (dc_glyph), de
            ld b, 8
dg_row:
            ld a, (hl)
            xor c
            bit 0, b                ; (rows 0, 2, ...: B = 8, 6, ...)
            jp z, dg_even
            or $AA
            jp dg_put
dg_even:
            or $55
dg_put:
            ld (de), a
            inc hl
            inc de
            djnz dg_row
            ld a, C_WHITE
            ld (dc_fg), a
            xor a
            ld (dc_bg), a
            ret
dc_fg:      db 0
dc_bg:      db 0
dc_grey:    ds 8
tx_grey:    db 0
tx_x:       dw 0
tx_y:       db 0
tx_fg:      db C_WHITE
tx_bg:      db C_BLACK
dc_glyph:   dw 0
num_buf:    ds 6
