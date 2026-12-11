; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; sound.asm: the sounds' timing, a port of AGI v2.917's player that runs
; from the 60 Hz timer (AGI 7ECFh start, 7F55h tick, 7FFAh stop). The game
; waits for the flag a sound sets when it ends, so when a sound ends is part
; of the game. On a PC (machine type 0) only the first voice plays and
; counts; on a Tandy all four do. Making the sound on the AY is step 6;
; this only keeps the time. (Remake_SDL3's sound.c is the same in C.)

T_SOUND     EQU 3

; A = a sound: loaded (AGI 505Eh)
sound_load:
            ld (sl_num), a
            ld hl, G_SND_IN
            call bit_of
            ret nz
            ld a, (sl_num)          ; AGI 50A4h
            ld c, a
            ld a, 3
            call script_add
            ld a, (sl_num)
            ld e, T_SOUND
            call res_find
            jp c, sl_missing
            ld a, (sl_num)
            ld hl, G_SND_IN
            call bit_of
            ld a, b
            or (hl)
            ld (hl), a
            ret
sl_missing:
            ld a, (sl_num)
            ld b, a
            ld a, E_SOUND
            jp agi_fail

; the sound playing stops: its flag is set (AGI 516Ch)
sound_stop:
            ld a, (snd_playing)
            or a
            ret z
; AGI 7FFAh
snd_stop_now:
            xor a
            ld (snd_playing), a
            ld a, (snd_flag)
            jp flag_set

; A = a sound, C = the flag to set when it ends (AGI 510Bh)
sound_start:
            ld (sl_num), a
            ld a, c
            ld (sl_flag), a
            call sound_stop
            ld a, (sl_flag)
            ld (snd_flag), a
            call flag_reset
            ld a, (sl_num)
            ld hl, G_SND_IN
            call bit_of
            jp z, sl_missing        ; (error 9: not loaded)
            ld a, (sl_num)
            ld e, T_SOUND
            call res_find
            ld a, (res_page0)
            ld (snd_page0), a
            ld hl, (res_ptr0)
            ld (snd_ptr0), hl
            ld hl, (res_len)
            ld (snd_len), hl
            ld ix, snd_voices       ; AGI 7ECFh: each voice's first note
            ld de, 0
            ld b, 4
ss_voice:
            push bc
            push de
            ld hl, (snd_len)        ; (a sound under 8 bytes: nothing)
            ld bc, 8
            or a
            sbc hl, bc
            jp c, ss_short
            call snd_word
            jp ss_pos
ss_short:
            ld hl, (snd_len)
ss_pos:
            ld (ix + SV_POS), l
            ld (ix + SV_POS + 1), h
            ld (ix + SV_DUR), 1
            ld (ix + SV_DUR + 1), 0
            ld (ix + SV_ACTIVE), $FF
            pop de
            inc de
            inc de
            ld bc, SV_SIZE
            add ix, bc
            pop bc
            djnz ss_voice
            ld a, (agi_machine)     ; a PC: one voice
            or a
            ld a, 1
            jp z, ss_voices
            ld a, 4
ss_voices:
            ld (snd_count), a
            ld (snd_left), a
            ld a, 1
            ld (snd_playing), a
            ret

; AGI 7F55h: a 60 Hz tick of the sound playing
sound_tick60:
            ld a, (snd_playing)
            or a
            ret z
            ld a, (G_FLAGS + F_SOUND)
            or a
            jp z, snd_stop_now
            push ix
            call st_voices
            pop ix
            ld a, (snd_left)
            or a
            ret nz
            jp snd_stop_now
st_voices:
            ld ix, snd_voices
            ld a, (snd_count)
            ld b, a
st_voice:
            push bc
            ld a, (ix + SV_ACTIVE)
            or a
            jp z, st_next
            ld l, (ix + SV_DUR)     ; the note goes on?
            ld h, (ix + SV_DUR + 1)
            dec hl
            ld (ix + SV_DUR), l
            ld (ix + SV_DUR + 1), h
            ld a, h
            or l
            jp nz, st_next
            ld e, (ix + SV_POS)     ; the next note: its length (FFFFh: the end)
            ld d, (ix + SV_POS + 1)
            push de
            inc de                  ; (past the end: the end)
            ld hl, (snd_len)
            or a
            sbc hl, de
            pop de
            ld hl, $FFFF
            jp c, st_len
            jp z, st_len
            call snd_word
st_len:
            ld a, h
            and l
            inc a
            jp nz, st_note
            ld hl, snd_left         ; this voice has ended
            dec (hl)
            ld (ix + SV_ACTIVE), 0
            jp st_next
st_note:
            ld (ix + SV_DUR), l
            ld (ix + SV_DUR + 1), h
            ld l, (ix + SV_POS)
            ld h, (ix + SV_POS + 1)
            ld de, 5
            add hl, de
            ld (ix + SV_POS), l
            ld (ix + SV_POS + 1), h
st_next:
            ld de, SV_SIZE
            add ix, de
            pop bc
            djnz st_voice
            ret

; DE = an offset in the sound playing: HL = the word there (slot 7 moves)
snd_word:
            ld hl, (snd_ptr0)
            ld a, h
            sub WINDOW >> 8
            ld h, a
            add hl, de
            ld a, h
            rlca
            rlca
            rlca
            and 7
            ld c, a
            ld a, (snd_page0)
            add a, c
            nextreg $57, a
            ld c, a
            ld a, h
            and $1F
            or WINDOW >> 8
            ld h, a
            ld e, (hl)
            inc l                   ; (the next byte may be on the next page)
            jp nz, sw_high
            inc h
            jp nz, sw_high
            ld a, c
            inc a
            nextreg $57, a
            ld h, WINDOW >> 8
sw_high:
            ld d, (hl)
            ex de, hl
            ret

SV_POS      EQU 0                   ; (word) DS:177E: the next note
SV_DUR      EQU 2                   ; (word) DS:1786: ticks left of this one
SV_ACTIVE   EQU 4                   ; DS:178E
SV_SIZE     EQU 5

sl_num:     db 0
sl_flag:    db 0
snd_playing: db 0                   ; DS:124E
snd_flag:   db 0                    ; DS:1260
snd_count:  db 0                    ; DS:17FA / 2
snd_left:   db 0                    ; DS:17FC
snd_page0:  db 0
snd_ptr0:   dw 0
snd_len:    dw 0
snd_voices: ds 4 * SV_SIZE
