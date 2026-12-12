; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; host.asm: what the interpreter needs from the machine: time, keys, and
; the screen kept up to date. The PC interpreter had a 60 Hz timer and the
; BIOS keyboard; here the Next's frames (50 a second) stand in for the
; timer, six ticks every five frames, and the keyboard is read each frame
; and turned into the PC's key codes.
;
; The checks (test/lockstep.py) stop at each host_* routine and do its
; work themselves, giving the program the keys and time the PC got.
;
; Keys: letters, digits, Space and Enter as they are; Caps Shift for
; capitals; Symbol Shift for the Spectrum's symbols. Caps Shift with 5, 6,
; 7, 8: the arrows (they walk Larry). Caps Shift + 0 (Delete): backspace.
; Caps Shift + 1 (Edit): Esc. Caps Shift + 3 (True Video): Tab. Inv Video (Caps Shift + 4) then 1-9, 0: the
; function keys F1-F10. Graph (Caps Shift + 9) then a letter: Ctrl and the
; letter. Symbol Shift + Z, X, V, D, E, I, M, P: the Alt keys LSL1 uses
; (in place of those keys' symbols; the rest keep theirs).

KEYS_MAX    EQU 16

; A = 0 in the cycle's wait, 1 in any other: until the next 60 Hz tick
host_wait:
            ld a, (irq_mode)        ; the interrupt counts the ticks (sys.asm)
            or a
            jp z, hw_by_frame
hw_irq:
            ld a, (irq_frame)       ; the screen and keys, once a tick
            or a
            jr z, hw_owing
            xor a
            ld (irq_frame), a
            call dirty_show
            call keys_scan
hw_owing:
            ld hl, irq_ticks
            ld a, (hl)
            or a
            jr nz, hw_one
            call idle
            jr hw_irq
hw_one:                             ; hand over every tick owed at once: on the
            dec (hl)                ; PC the timer counted them in real time while
            call agi_tick60         ; a room loaded, so only one cycle comes early
            ld hl, irq_ticks        ; (one at a time, the animations ran fast for
            ld a, (hl)              ; a moment after each new room)
            or a
            jr nz, hw_one
            ret
hw_by_frame:                        ; (without: the frames, for the test's model)
            ld a, (hw_owed)         ; (the ticks owed by the last frame)
            or a
            jp nz, hw_tick
            call dirty_show
            call wait_frame
            call keys_scan
            ld a, (hw_frac)         ; 60 ticks for every 50 frames
            add a, 6
            ld b, 0
hw_count:
            cp 5
            jp c, hw_counted
            sub 5
            inc b
            jp hw_count
hw_counted:
            ld (hw_frac), a
            ld a, b
            ld (hw_owed), a
            or a
            ret z
hw_tick:
            dec a
            ld (hw_owed), a
            jp agi_tick60

hw_frac:    db 0
hw_owed:    db 0

; Z if no key is waiting (the BIOS's int 16h, 1)
host_key_ready:
            ld a, (keys_n)
            or a
            ret

; HL = the next key: scan code << 8 | ASCII (int 16h, 0); 0 if none
host_key_read:
            ld a, (keys_n)
            or a
            ld hl, 0
            ret z
            dec a
            ld (keys_n), a
            ld hl, (keys_buf)
            push hl
            ld hl, keys_buf + 2     ; the rest move up
            ld de, keys_buf
            ld bc, 2 * (KEYS_MAX - 1)
            ldir
            pop hl
            ret

; HL = the BIOS's time of day (int 1Ah): the frames so far stand in
host_bios_ticks:
            ld hl, (hw_frames)
            ld a, h
            or l
            ret nz
            inc hl
            ret

; the keyboard: each key just pressed into keys_buf
keys_scan:
            ld hl, (hw_frames)
            inc hl
            ld (hw_frames), hl
            ld bc, $FEFE            ; the shifts first
            in a, (c)
            cpl
            and 1
            ld (ks_caps), a
            ld b, $7F
            in a, (c)
            cpl
            and 2
            ld (ks_sym), a
            ld hl, ks_rows
            ld de, ks_last
            ld b, $FE               ; the 8 half-rows
            ld c, 0                 ; (the key's number: half-row * 5 + bit)
ks_row:
            push bc
            ld c, $FE
            in a, (c)
            cpl
            and $1F
            ld b, a
            ld a, (de)              ; the ones down now that weren't before
            cpl
            and b
            ex af, af'
            ld a, b
            ld (de), a
            ex af, af'
            pop bc
            push bc
            push de
            ld e, 5
ks_bit:
            rrca
            push af
            call c, ks_pressed
            pop af
            inc c
            dec e
            jp nz, ks_bit
            pop de
            pop bc
            inc de
            ld a, c
            add a, 5
            ld c, a
            rlc b
            ld a, b
            cp $FE
            jp nz, ks_row
            ret

; key C (0-39) was just pressed
ks_pressed:
            push bc
            push de
            push hl
            ld a, c
            or a                    ; (the shifts alone are nothing)
            jp z, kp_done
            cp 36
            jp z, kp_done
            ld e, c
            ld d, 0
            ld a, (ks_fkey)         ; Inv Video, then a digit: a function key
            or a
            jp z, kp_plain
            ld b, a
            xor a
            ld (ks_fkey), a
            ld a, b
            cp $FE                  ; Graph, then a letter: Ctrl and the letter
            jp nz, kp_fkey
            ld hl, ks_letters
            add hl, de
            ld a, (hl)
            sub 'a'
            cp 26
            jp nc, kp_plain
            inc a
            ld l, a
            ld h, 0
            jp kp_put
kp_fkey:
            ld hl, ks_fkeys
            add hl, de
            ld a, (hl)
            or a
            jp z, kp_plain
            ld h, a
            ld l, 0
            jp kp_put
kp_plain:
            ld a, (ks_sym)
            or a
            jp z, kp_not_sym
            ld hl, ks_symbols
            add hl, de
            ld a, (hl)
            ld l, a
            ld h, 0
            bit 7, a                ; an Alt key: its scan code, ASCII 0
            jp z, kp_put
            and $7F
            ld h, a
            ld l, 0
            jp kp_put
kp_not_sym:
            ld a, (ks_caps)
            or a
            jp z, kp_lower
            ld hl, ks_capped        ; (words: the arrows and such)
            add hl, de
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            ld a, h
            cp $FE                  ; Inv Video (FFh): wait for the digit; Graph (FEh): the letter
            jp c, kp_put
            ld (ks_fkey), a
            jp kp_done
kp_lower:
            ld hl, ks_letters
            add hl, de
            ld a, (hl)
            ld l, a
            ld h, 0
kp_put:
            ld a, h
            or l
            jp z, kp_done
            ld a, (keys_n)
            cp KEYS_MAX
            jp nc, kp_done
            inc a
            ld (keys_n), a
            dec a
            ex de, hl
            ld l, a
            ld h, 0
            add hl, hl
            ld bc, keys_buf
            add hl, bc
            ld (hl), e
            inc hl
            ld (hl), d
kp_done:
            pop hl
            pop de
            pop bc
            ret

; the keys, by half-row (FEh, FDh, FBh, F7h, EFh, DFh, BFh, 7Fh), bit 0 first
ks_letters:
            db 0, "zxcv", "asdfg", "qwert", "12345", "09876", "poiuy", 13, "lkjh", " ", 0, "mnb"
ks_symbols: ; (80h + a scan code: that Alt key, ASCII 0)
            db 0, $80 + 44, $80 + 45, "?", $80 + 47             ; Alt-Z (quit), Alt-X (skip the quiz), Alt-V (the version)
            db "~|", $80 + 32, "{}"                     ; Alt-D (Sierra's debug mode)
            db "<>", $80 + 18, "<>"                     ; Alt-E (debug: where things are)
            db "!@#$%", "_)(", 39, "&"
            db $80 + 25, ";", $80 + 23, "]["            ; Alt-P (debug: the priority screen), Alt-I (debug: an object)
            db 13, "=+-^"
            db " ", 0, $80 + 50, ",*"                   ; Alt-M (debug: memory)
ks_capped:  ; words: scan code << 8 | ASCII
            dw 0, 'Z', 'X', 'C', 'V'
            dw 'A', 'S', 'D', 'F', 'G'
            dw 'Q', 'W', 'E', 'R', 'T'
            dw $011B, $4600, $0F09, $FF00, $4B00    ; Edit: Esc; Caps Lock: Scroll Lock; True Video: Tab; Inv Video; 5: left
            dw $0E08, $FE00, $4D00, $4800, $5000    ; Delete; Graph: Ctrl; 8 right, 7 up, 6 down
            dw 'P', 'O', 'I', 'U', 'Y'
            dw $1C0D, 'L', 'K', 'J', 'H'
            dw $011B, 0, 'M', 'N', 'B'          ; Break: Esc
ks_fkeys:   ; after Inv Video: the digits as F1-F10 (scan codes 3Bh-44h)
            db 0, 0, 0, 0, 0
            db 0, 0, 0, 0, 0
            db 0, 0, 0, 0, 0
            db $3B, $3C, $3D, $3E, $3F
            db $44, $43, $42, $41, $40
            db 0, 0, 0, 0, 0
            db 0, 0, 0, 0, 0
            db 0, 0, 0, 0, 0

ks_caps:    db 0
ks_sym:     db 0
ks_fkey:    db 0
ks_last:    ds 8                    ; what each half-row had down last time
ks_rows:
hw_frames:  dw 0
keys_n:     db 0
keys_buf:   ds 2 * KEYS_MAX
