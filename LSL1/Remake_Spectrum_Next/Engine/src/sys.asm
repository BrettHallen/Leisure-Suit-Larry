; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; sys.asm: the Next registers and the files (after the Lemmings remake's).

; A = NextReg A
get_reg:
            push af                 ; (with the interrupts off: the interrupt reads NextRegs too)
            ld a, i                 ; P/V: they were on
            di
            ld bc, REG_SELECT
            jp pe, gr_on
            pop af
            out (c), a
            inc b
            in a, (c)
            ret
gr_on:
            pop af
            out (c), a
            inc b
            in a, (c)
            ei
            ret

; ------------------------------------------------------------------ the interrupt
;
; The PC played the sound from its 60 Hz timer interrupt, whatever the game
; was doing. So does the Next (Brett heard the music slow down while the
; game was busy when it ran from the main loop). CTC channel 0 interrupts
; every 256 * 64 clocks (about 1709 a second at 28 MHz); each period adds
; its length in 65536ths of a 60 Hz tick (irq_step, by the video timing:
; ov_save.asm s_sound sets it all up) to irq_acc, and each tick that
; passes runs irq_tick. Channel 1 counts channel 0's periods, so those of
; an interrupt that came late still count (as in the Lemmings remake).

ctc_isr:
            push af
            push bc
            push de
            push hl
            nextreg $C9, $01        ; acknowledge CTC 0, or it blocks the next one
            ld bc, CTC1             ; the periods since the last interrupt, by channel 1's count
            in a, (c)
            ld hl, ctc1_last
            ld b, (hl)
            ld (hl), a
            ld a, b
            sub (hl)
            jr z, ci_done
            ld b, a
ci_period:
            ld de, (irq_step)
            ld hl, (irq_acc)
            add hl, de
            ld (irq_acc), hl
            jr nc, ci_next
            push bc
            call irq_tick
            pop bc
ci_next:
            djnz ci_period
ci_done:
            pop hl
            pop de
            pop bc
            pop af
            ei
            reti

other_isr:
            nextreg $C8, $FF
            nextreg $C9, $FF
            nextreg $CA, $FF
            ei
            reti

; a 60 Hz tick: one more owed to the game (host_wait), the screen may be
; shown, and the sound plays on (not while esxDOS has slots 0-3)
irq_tick:
            ld hl, irq_ticks
            inc (hl)
            jr nz, it_frame
            dec (hl)                ; (at most 255 owed)
it_frame:
            ld a, 1
            ld (irq_frame), a
            ld a, (in_esx)
            or a
            ret nz
            jp sound_tick60

; the interrupts back on, if the Next uses them (A goes)
irq_on:
            ld a, (irq_mode)
            or a
            ret z
            ei
            ret

irq_allow:  db 1                    ; (test/run_nex.py makes it 0: its model has no interrupts)
irq_mode:   db 0                    ; 1: the CTC interrupt runs (the sound and the ticks)
irq_ticks:  db 0                    ; ticks owed to the game
irq_frame:  db 0                    ; a tick has passed: show the screen, read the keys
in_esx:     db 0
ctc1_last:  db 0
irq_step:   dw 0
irq_acc:    dw 0

; nothing to do until the next interrupt (the test's model moves its clock on to it)
idle:
            ret

; until the start of the next frame: the beam reaching line 192 (just below
; the ULA's screen), by the Next's video line registers (1Eh, 1Fh). Then
; frame_done (the test's model counts frames there).
wait_frame:
            call video_line
            jp z, wait_frame        ; (still on line 192 from last time)
wf_wait:
            call video_line
            jp nz, wf_wait
            jp frame_done

; Z if the beam is on line 192
video_line:
            ld a, $1E
            call get_reg
            and 1
            ret nz
            ld a, $1F
            call get_reg
            cp 192
            ret

; ------------------------------------------------------------------ files
;
; esxDOS (RST 08h) needs the 48K BASIC ROM in slots 0-1 and bank 5 in slots
; 2-3. For now they stay there all the time; once the screen buffer uses
; slots 2-3, files_on / files_off will put them back around each call.
; File names are from the NEX's folder. Interrupts are off.

; open the file named at IX: carry if it can't be
file_open:
            di
            ld a, '*'
            ld b, $01              ; read; the file must exist
            rst $08
            db F_OPEN
            ret c
            ld (file_handle), a
            ret

; the next 8K of the file into page A (through slot 7): BC = the bytes read
file_page:
            nextreg $57, a
            ld a, (file_handle)
            ld ix, WINDOW
            ld bc, $2000
            rst $08
            db F_READ
            ret nc
            ld bc, 0
            ret

file_close:
            ld a, (file_handle)
            rst $08
            db F_CLOSE
            ret

; the file named at IX into at most B pages from page A: carry if it can't
; be read; A = the pages it filled
load_file:
            ld (lf_page), a
            ld (lf_first), a
            push bc
            call file_open
            pop bc
            ret c
lf_next:
            push bc
            ld a, (lf_page)
            call file_page
            pop de
            ld a, b
            or c
            jp z, lf_done
            ld hl, lf_page
            inc (hl)
            ld b, d
            djnz lf_next
lf_done:
            call file_close
            ld a, (lf_first)
            ld b, a
            ld a, (lf_page)
            sub b
            or a
            ret

; an esxDOS call from an overlay (ov_save.asm): esx_fn = the call, A, B,
; BC, DE as it wants, HL = its name or buffer in page SAVE_PAGE (at WINDOW,
; given in IX too). Slots 0-3 get the ROM and bank 5 for it, then the
; overlay and the screen buffer back. Carry if it failed.
esx_call:
            di
            ld (esx_a), a
            ld a, 1
            ld (in_esx), a
            push hl
            pop ix
            nextreg $57, SAVE_PAGE
            nextreg $50, $FF
            nextreg $51, $FF
            nextreg $52, 10
            nextreg $53, 11
            ld a, (esx_a)
            rst $08
esx_fn:     db 0
            ld (esx_a), a
            push af
            ld a, (ov_cur)
            nextreg $50, a
            nextreg $51, BUF_PAGE + 1
            nextreg $52, BUF_PAGE + 2
            nextreg $53, BUF_PAGE + 3
            xor a
            ld (in_esx), a
            ld a, (irq_mode)        ; the interrupts back on, if the Next uses them
            or a
            jr z, ec_done
            push bc                 ; (BC: the bytes read or written)
            ld bc, CTC1             ; (the periods while they were off: not made up)
            in a, (c)
            ld (ctc1_last), a
            pop bc
            ei
ec_done:
            pop af
            ld a, (esx_a)
            ret

esx_a:      db 0
file_handle: db 0
lf_page:    db 0
lf_first:   db 0
