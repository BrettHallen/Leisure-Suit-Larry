; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; sys.asm: the Next registers and the files (after the Lemmings remake's).

; A = NextReg A
get_reg:
            ld bc, REG_SELECT
            out (c), a
            inc b
            in a, (c)
            ret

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
            ld (esx_a), a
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
            ld a, (ov_cur)
            nextreg $50, a
            nextreg $51, BUF_PAGE + 1
            nextreg $52, BUF_PAGE + 2
            nextreg $53, BUF_PAGE + 3
            ld a, (esx_a)
            ret

esx_a:      db 0
file_handle: db 0
lf_page:    db 0
lf_first:   db 0
