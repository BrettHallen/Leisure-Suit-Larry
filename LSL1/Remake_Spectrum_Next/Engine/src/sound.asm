; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; sound.asm: the sound player, a port of AGI v2.917's, run from the 60 Hz
; timer (AGI 7ECFh start, 7F55h tick, 7FFAh stop, 802Ch note out, 809Bh
; volume out). Remake_SDL3's sound.c is the same in C.
;
; A SOUND resource starts with four offsets, one per voice (three tones and
; the noise). Each voice is a list of 5-byte notes: how long (60ths of a
; second, a word), the two bytes for the Tandy's sound chip (an SN76496:
; the data byte, then the latch byte), then the attenuation (low 4 bits,
; 0 loud .. 15 off). FFFFh ends the voice. Each tone note starts a volume
; envelope (DS:17AE, a step a tick, 80h ends it) and the sound volume v23
; counts while it runs. The game waits for the flag a sound sets when it
; ends, so when a sound ends is part of the game.
;
; On a Tandy (machine type 2, the Next's) all four voices play and the
; bytes go to chip_out, which plays them on the Next's AY chips. On a PC
; (machine type 0, kept for the checks against the PC original) only the
; first voice counts and the Next makes no sound: the PC speaker isn't
; copied.
;
; chip_out turns the SN76496's bytes into the AYs' (TurboSound): AY 1's
; tones A, B, C play voices 0-2 and AY 2's channel A the noise. The Next's
; AYs run at 1.75 MHz, the Tandy's chip at 3.579545 MHz, so an AY tone
; period is the SN divider * 0.978 (divider - divider * 23 / 1024).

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
            jr c, sl_missing
            ld a, (sl_num)
            ld hl, G_SND_IN
            call bit_of
            ld a, b
            or (hl)
            ld (hl), a
            ret
sl_missing:
            call irq_on
            ld a, (sl_num)
            ld b, a
            ld a, E_SOUND
            jp agi_fail

; the sound playing stops: its flag is set (AGI 516Ch)
sound_stop:
            ld a, (snd_playing)
            or a
            ret z
            di                      ; (the interrupt plays it: not while it changes)
            call snd_stop_now
            jp irq_on
; AGI 7FFAh
snd_stop_now:
            ld a, (agi_machine)     ; (a PC: the speaker, not copied)
            or a
            jr z, ssn_flag
            ld a, $9F               ; every voice off: 9Fh, BFh, DFh, FFh
ssn_off:
            push af
            call chip_out
            pop af
            add a, $20
            jr nc, ssn_off
ssn_flag:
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
            di                      ; (the interrupt plays it: not while it changes)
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
            jr c, ss_short
            call snd_word
            jr ss_pos
ss_short:
            ld hl, (snd_len)
ss_pos:
            ld (ix + SV_POS), l
            ld (ix + SV_POS + 1), h
            ld (ix + SV_DUR), 1
            ld (ix + SV_DUR + 1), 0
            ld (ix + SV_ACTIVE), $FF
            ld (ix + SV_ENV), $FF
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
            jr z, ss_voices
            ld a, 4
ss_voices:
            ld (snd_count), a
            ld (snd_left), a
            ld a, 1
            ld (snd_playing), a
            jp irq_on

; AGI 7F55h: a 60 Hz tick of the sound playing
sound_tick60:
            ld a, (snd_playing)
            or a
            ret z
            ld a, $57               ; (slot 7 put back after)
            call get_reg
            push af
            push ix
            ld a, (G_FLAGS + F_SOUND)
            or a
            jr z, stk_stop
            call st_voices
            ld a, (snd_left)
            or a
            jr nz, stk_end
stk_stop:
            call snd_stop_now
stk_end:
            pop ix
            pop af
            nextreg $57, a
            ret
st_voices:
            ld ix, snd_voices
            xor a
            ld (st_v), a
st_voice:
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
            jp nz, st_volume
            ld a, (st_v)            ; a new note: its envelope starts (not the noise's)
            cp 3
            jr z, st_env
            ld (ix + SV_ENV), 0
st_env:
            ld e, (ix + SV_POS)     ; the next note: its length (FFFFh: the end)
            ld d, (ix + SV_POS + 1)
            push de
            inc de                  ; (past the end: the end)
            ld hl, (snd_len)
            or a
            sbc hl, de
            pop de
            ld hl, $FFFF
            jr c, st_len
            jr z, st_len
            call snd_word
st_len:
            ld a, h
            and l
            inc a
            jr nz, st_note
            ld hl, snd_left         ; this voice has ended
            dec (hl)
            ld (ix + SV_ACTIVE), 0
            ld (ix + SV_ATT), 15
            jr st_volume
st_note:
            ld (ix + SV_DUR), l
            ld (ix + SV_DUR + 1), h
            ld l, (ix + SV_POS)
            ld h, (ix + SV_POS + 1)
            push hl
            ld de, 5
            add hl, de
            ld (ix + SV_POS), l
            ld (ix + SV_POS + 1), h
            ex de, hl               ; (a note cut short by the end: bytes 0)
            ld hl, (snd_len)
            or a
            sbc hl, de
            pop de
            ld bc, 0
            jr c, st_out
            inc de
            inc de
            push de
            call snd_word           ; L the data byte, H the latch byte
            pop de
            push hl
            inc de
            inc de
            call snd_word
            ld a, l
            and 15
            ld (ix + SV_ATT), a
            pop bc
st_out:                             ; AGI 802Ch: B the latch byte, C the data byte
            ld a, (agi_machine)
            or a
            jr z, st_volume
            push bc
            ld a, b
            call chip_out
            pop bc
            ld a, b
            and $E0
            cp $E0
            ld a, c
            call nz, chip_out       ; (the noise has no data byte)
st_volume:
            call volume_out
st_next:
            ld de, SV_SIZE
            add ix, de
            ld hl, st_v
            inc (hl)
            ld a, (snd_count)
            cp (hl)
            jp nz, st_voice
            ret

; AGI 809Bh: voice st_v's volume (its record IX), through its envelope
volume_out:
            ld a, (ix + SV_ATT)
            cp 15
            jr z, vo_out
            ld e, (ix + SV_ENV)
            inc e
            jp z, vo_tandy          ; (no envelope running)
            dec e
            ld d, 0
            ld hl, G_ENV
            add hl, de
            ld a, (hl)
            cp $80
            jr nz, vo_step
            ld (ix + SV_ENV), $FF   ; its end: the volume no longer counts
            ld a, (ix + SV_EATT)
            ld (ix + SV_ATT), a
            jr vo_tandy
vo_step:
            inc (ix + SV_ENV)
            add a, (ix + SV_ATT)
            jp p, vo_pos
            xor a
vo_pos:
            cp 16
            jr c, vo_low
            ld a, 15
vo_low:
            ld (ix + SV_EATT), a
            ld hl, G_VARS + V_VOLUME
            add a, (hl)
            jr c, vo_15
            cp 16
            jr c, vo_tandy
vo_15:
            ld a, 15
vo_tandy:
            ld b, a                 ; AGI 80FDh: on a Tandy the loud ones 2 quieter
            ld a, (agi_machine)
            cp 2
            ld a, b
            jr nz, vo_out
            cp 8
            jr nc, vo_out
            add a, 2
vo_out:
            ld b, a
            ld a, (agi_machine)
            or a
            ret z
            ld a, (st_v)            ; the latch byte: 90h, B0h, D0h, F0h (DS:17F2)
            rrca
            rrca
            rrca
            or $90
            or b
            jp chip_out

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
            jr nz, sw_high
            inc h
            jr nz, sw_high
            ld a, c
            inc a
            nextreg $57, a
            ld h, WINDOW >> 8
sw_high:
            ld d, (hl)
            ex de, hl
            ret

; ------------------------------------------------------------------ the AYs

; A = $FF AY 1, $FE AY 2
ay_chip:
            ld bc, $FFFD
            out (c), a
            ret
; E = an AY register, A = its value
ay_reg:
            ld bc, $FFFD
            out (c), e
            ld b, $BF
            out (c), a
            ret

; A = a byte for the Tandy's chip (port C0h): the AYs' registers to match
chip_out:
            ld c, a
            bit 7, a
            jr z, co_data
            rrca                    ; a latch byte: 1 vvt dddd (v voice, t 1: volume)
            rrca
            rrca
            rrca
            and 7
            ld (sn_reg), a
            rrca
            jr nc, co_tone
            and 3                   ; a volume: dddd the attenuation
            ld e, a
            ld a, c
            and 15
            ld hl, ay_vols
            add a, l
            ld l, a
            jr nc, co_vol
            inc h
co_vol:
            ld d, (hl)
            ld a, e
            cp 3
            ld a, $FF
            jr nz, co_chip
            ld a, $FE               ; (the noise: AY 2's channel A)
            ld e, 0
co_chip:
            push de
            call ay_chip
            pop de
            ld a, 8
            add a, e
            ld e, a
            ld a, d
            jp ay_reg
co_tone:
            and 3
            cp 3
            jr nz, co_low
            ld a, c                 ; the noise's control: 0 f rr
            and 7
            ld (sn_noise), a
            jp noise_out
co_low:
            ld b, a
            call sn_div             ; dddd: the divider's low 4 bits
            ld a, (hl)
            and $F0
            ld e, a
            ld a, c
            and 15
            or e
            ld (hl), a
            ld a, b
            jp tone_out
co_data:
            ld a, (sn_reg)          ; a data byte: xxdddddd, a tone's bits 4-9
            bit 0, a
            ret nz
            rrca
            cp 3
            ret z
            ld b, a
            call sn_div
            ld a, c
            and $3F
            rlca
            rlca
            rlca
            rlca
            ld e, a
            and 3
            ld d, a
            ld a, e
            and $F0
            ld e, a
            ld a, (hl)
            and 15
            or e
            ld (hl), a
            inc hl
            ld (hl), d
            ld a, b
; voice A (0-2)'s divider changed: its AY tone period
tone_out:
            push af
            call sn_div
            ld e, (hl)
            inc hl
            ld d, (hl)
            ex de, hl
            call ay_period
            push hl
            ld a, $FF
            call ay_chip
            pop hl
            pop af
            push af
            add a, a
            ld e, a
            ld a, l
            call ay_reg
            inc e
            ld a, h
            call ay_reg
            pop af
            cp 2                    ; (the noise may run at voice 2's rate)
            ret nz
            ld a, (sn_noise)
            and 3
            cp 3
            ret nz
; the noise's control or rate changed: rr 0-2 a divider of 16, 32, 64; 3 voice 2's
noise_out:
            ld a, (sn_noise)
            and 3
            ld hl, 16
            jr z, no_rate
            ld hl, 32
            dec a
            jr z, no_rate
            ld hl, 64
            dec a
            jr z, no_rate
            ld hl, (sn_divs + 4)
no_rate:
            call ay_period
            push hl
            ld a, $FE
            call ay_chip
            pop hl
            ld a, (sn_noise)
            and 4
            jr z, no_periodic
            ld a, h                 ; white noise: the AY's noise period (to 31)
            or a
            jr nz, no_max
            ld a, l
            cp 32
            jr c, no_white
no_max:
            ld a, 31
no_white:
            ld e, 6
            call ay_reg
            ld a, $37
            jr no_mix
no_periodic:
            add hl, hl              ; periodic noise: a tone 16 times lower
            add hl, hl
            add hl, hl
            add hl, hl
            ld a, h
            cp 16
            jr c, no_tone
            ld hl, $0FFF
no_tone:
            ld e, 0
            ld a, l
            call ay_reg
            inc e
            ld a, h
            call ay_reg
            ld a, $3E
no_mix:
            ld e, 7
            jp ay_reg

; A = voice 0-2: HL = where its divider is kept
sn_div:
            ld hl, sn_divs
            add a, a
            add a, l
            ld l, a
            ret nc
            inc h
            ret

; HL = an SN divider (0 is 1024): HL = the AY's period for the same note
ay_period:
            ld a, h
            or l
            jr nz, ap_mul
            ld h, 4
ap_mul:
            push hl
            ld d, h                 ; * 23
            ld e, l
            add hl, hl
            ld b, h
            ld c, l
            add hl, hl
            push hl
            add hl, hl
            add hl, hl
            add hl, bc
            pop bc
            add hl, bc
            add hl, de
            ld a, h                 ; / 1024
            rrca
            rrca
            and $3F
            ld e, a
            ld d, 0
            pop hl
            or a
            sbc hl, de
            ret

; the SN's attenuation (2 dB steps, 15 off) as an AY volume (about 3 dB steps)
ay_vols:    db 15, 14, 13, 11, 10, 10, 9, 8, 8, 7, 6, 6, 5, 4, 4, 0

SV_POS      EQU 0                   ; (word) DS:177E: the next note
SV_DUR      EQU 2                   ; (word) DS:1786: ticks left of this one
SV_ACTIVE   EQU 4                   ; DS:178E
SV_ENV      EQU 5                   ; DS:1796: the envelope's step (FFh: none)
SV_ATT      EQU 6                   ; DS:179E: 0 loud .. 15 off
SV_EATT     EQU 7                   ; DS:179F: the envelope's last level
SV_SIZE     EQU 8

sl_num:     db 0
sl_flag:    db 0
snd_playing: db 0                   ; DS:124E
snd_flag:   db 0                    ; DS:1260
snd_count:  db 0                    ; DS:17FA / 2
snd_left:   db 0                    ; DS:17FC
st_v:       db 0
snd_page0:  db 0
snd_ptr0:   dw 0
snd_len:    dw 0
snd_voices: ds 4 * SV_SIZE
sn_reg:     db 0                    ; the SN register latched last (voice * 2 + volume)
sn_noise:   db 0                    ; the noise's control
sn_divs:    dw 0, 0, 0              ; the tones' dividers
