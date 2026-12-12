; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; ov_save.asm: an overlay (ovl.asm) for saved games, in the PC's own file
; format, so a game saved here restores in the DOS game and the desktop
; remake, and the other way round. After Remake_SDL3's save.c, a port of
; AGI 2753h (save), 2512h (restore), 851Eh-8BC6h (their screens) and
; 6755h (loading and drawing it all again after a restore).
;
; A saved game: 31 bytes, the description typed; then five blocks, each a
; length (2 bytes, low first) and the bytes:
;   1. DS:0002-05E2: game id, variables, flags, clock, horizon, block,
;      key map, strings, text settings and more
;   2. the animated objects, 2Bh bytes each
;   3. OBJECT after its 3-byte header (decrypted), with each item's room
;   4. the script: what was loaded and drawn since the room began, 2 bytes
;      an entry (type, number)
;   5. the logics loaded and where each starts, 4 bytes each, FFFFh at the
;      end (AGI 1364h)
;
; The PC's disk is pretend: drive C: is the folder LSL1.NEX is in, and the
; current directory is \SIERRA in it (made if it isn't there), so saves go
; in LSL1/SIERRA/LLLLLSG.1 to .12 as on the PC.
;
; The data lives in page SAVE_PAGE (data.asm), seen through slot 7 when
; needed (dp_in); esxDOS reads and writes there too (sys.asm esx_call).
; Text for the screen is put together here, in the overlay's own page.

#include "defs.asm"
#include "data.asm"
#include "ovl.asm"
#include "../build/labels.asm"

F_WRITE     EQU $9E
F_FSTAT     EQU $A1
F_OPENDIR   EQU $A3
F_MKDIR     EQU $AA
F_UNLINK    EQU $AD

D_DS        EQU WINDOW + SV_DS
D_SCRIPT    EQU WINDOW + SV_SCRIPT
D_OBJS      EQU WINDOW + SV_OBJS
D_OBJECT    EQU WINDOW + SV_OBJECT
D_LOGICS    EQU WINDOW + SV_LOGICS
D_NAME      EQU WINDOW + SV_FILE            ; a file's name for esxDOS
D_HDR       EQU WINDOW + SV_FILE + $80      ; a save's first 40 bytes
D_STAT      EQU WINDOW + SV_FILE + $C0      ; F_FSTAT's 11 bytes
D_LEN       EQU WINDOW + SV_FILE + $D0      ; a block's length

            org $0000
            ds 16                   ; (0008h is esxDOS's RST: no code there)
            jp s_init               ; 0010h
            jp s_save               ; 0013h
            jp s_restore            ; 0016h
            jp s_game_id            ; 0019h

; the data page in slot 7
dp_in:
            nextreg $57, SAVE_PAGE
            ret

; ------------------------------------------------------------------ the start

; DS:0000-05E2 and the logic table (DS:097D) as AGIDATA.OVL has them; the
; script empty and not noted yet (DS:1703 = 0), its size DS:0141's
s_init:
            ld hl, SV_DS
            ld de, 0
            ld b, 6
            call s_ds_copy
            ld hl, SV_LOGICS
            ld de, $097D
            ld b, 5
            call s_ds_copy
            call dp_in
            ld hl, D_SCRIPT
            ld de, D_SCRIPT + 1
            ld bc, 511
            ld (hl), 0
            ldir
            ld a, (D_DS + $0141)
            ld (script_size), a
            xor a
            ld (script_on), a
            ld (s_dir), a
            jp s_sound
; the AYs ready (at the start: sound.asm plays on them): TurboSound on, mono; AY 1 tones A, B, C only,
; AY 2 the noise on channel A; all quiet
s_sound:
            ld a, $08               ; NextReg 08h bit 1: TurboSound on (the rest as they are)
            call get_reg
            and $FE
            or 2
            nextreg $08, a
            ld a, $09               ; NextReg 09h bits 5-7: the AYs mono, as the Tandy's one speaker
            call get_reg
            or $E0
            nextreg $09, a
            ld hl, ay_start
si_next:
            ld a, (hl)
            inc hl
            or a
            jr z, s_timer
            cp $F8
            jr c, si_reg
            push hl
            call ay_chip
            pop hl
            jr si_next
si_reg:
            ld e, a
            ld a, (hl)
            inc hl
            push hl
            call ay_reg
            pop hl
            jr si_next
; the 60 Hz timer for the sound (sys.asm ctc_isr): hardware IM2, CTC 0's
; interrupt, channel 1 counting channel 0's periods (as the Lemmings remake)
s_timer:
            ld a, (irq_allow)
            or a
            ret z
            ld a, $11               ; the clock follows the video timing (NextReg 11h bits 2-0)
            call get_reg
            and 7
            add a, a
            ld e, a
            ld d, 0
            ld hl, irq_steps
            add hl, de
            ld a, (hl)
            inc hl
            ld h, (hl)
            ld l, a
            ld (irq_step), hl
            ld a, vectors >> 8
            ld i, a
            im 2
            nextreg $C0, $01        ; hardware IM2, the vectors at DF00h
            nextreg $C4, $00        ; no ULA or line interrupt
            nextreg $C5, $01        ; CTC channel 0 only
            nextreg $C6, $00
            nextreg $C8, $FF
            nextreg $C9, $FF
            nextreg $CA, $FF
            ld bc, CTC0
            ld a, $03               ; (reset)
            out (c), a
            out (c), a
            ld a, $A7               ; interrupt on, timer, prescaler 256, time constant follows
            out (c), a
            ld a, 64
            out (c), a
            ld bc, CTC1             ; channel 1 counts channel 0's periods
            ld a, $03
            out (c), a
            out (c), a
            ld a, $45
            out (c), a
            xor a
            out (c), a
            in a, (c)
            ld (ctc1_last), a
            ld a, 1
            ld (irq_mode), a
            ei
            ret
; each CTC period (256 * 64 clocks) in 65536ths of a 60 Hz tick, by NextReg
; 11h's video timing: 28, 28.57, 29.46, 30, 31, 32, 33, 27 MHz
irq_steps:  dw 2301, 2255, 2187, 2147, 2078, 2013, 1952, 2386

ay_start:   ; AY 2, then AY 1 (left selected): register, value (no register 0)
            db $FE, 7, $37, 8, 0, 9, 0, 10, 0
            db $FF, 7, $38, 8, 0, 9, 0, 10, 0, 0

; B * 256 bytes from DS:DE to the data page's HL (through s_tmp)
s_ds_copy:
            push bc
            push hl
            push de
            ld a, (ds_page)
            nextreg $57, a
            ld hl, WINDOW
            add hl, de
            ld de, s_tmp
            ld bc, 256
            ldir
            call dp_in
            pop de
            pop hl
            push hl
            push de
            ld de, WINDOW
            add hl, de
            ex de, hl
            ld hl, s_tmp
            ld bc, 256
            ldir
            pop de
            pop hl
            inc d
            inc h
            pop bc
            djnz s_ds_copy
            ret

; set.game.id (AGI 0E7Eh): the message, 6 letters at most, at DS:0002
s_game_id:
            ld a, (c_args)
            call msg_get
            call dp_in
            ld de, D_DS + 2
            ld b, 6
sgi_copy:
            ld a, (hl)
            or a
            jp z, sgi_end
            ld (de), a
            inc hl
            inc de
            djnz sgi_copy
sgi_end:
            xor a
            ld (de), a
            ret

; ------------------------------------------------------------------ save.game (AGI 2753h)

s_save:
            call s_begin
            ld a, 's'
            call s_dialog
            or a
            jp z, s_end
            ld hl, $0DAE            ; "About to save the game..."
            call s_confirm
            or a
            jp z, s_end
            ld hl, s_file
            call s_host_path
            ld a, F_OPEN            ; made, or emptied if it's there
            ld (esx_fn), a
            ld a, '*'
            ld b, $0E
            ld hl, D_NAME
            call esx_call
            jp c, ss_cant
            ld (s_handle), a
            call s_write_all
            push af
            call s_close
            pop af
            jp nc, s_end
            ld a, F_UNLINK          ; (it didn't all go: not left half written)
            ld (esx_fn), a
            ld a, '*'
            ld hl, D_NAME
            call esx_call
            ld hl, $0E3E            ; "The disk is full."
            call s_fmt
            call s_print
            jp s_end
ss_cant:
            ld hl, s_dir
            ld (s_args), hl
            ld hl, $0DE8            ; "The directory ... is full or the disk is write-protected."
            call s_fmt
            call s_print
            jp s_end

; the clock stops and '@' is the escape letter while the screens are up
; (so the \ in a directory isn't one)
s_begin:
            ld a, (text_escape)
            ld (s_esc), a
            ld a, '@'
            ld (text_escape), a
            ld a, 1
            ld (clock_paused), a
            ret
s_end:
            call text_close_window
            ld a, (s_esc)
            ld (text_escape), a
            xor a
            ld (clock_paused), a
            ret

s_close:
            ld a, F_CLOSE
            ld (esx_fn), a
            ld a, (s_handle)
            ld hl, D_NAME
            jp esx_call

; all of it to the file open: carry if it didn't all go
s_write_all:
            call s_pack                     ; block 1
            call dp_in
            ld hl, s_desc                   ; the description, 31 bytes
            ld de, D_HDR
            ld bc, 31
            ldir
            ld hl, D_HDR
            ld bc, 31
            call s_write
            ret c
            ld hl, D_DS + 2
            ld bc, $05E1
            call s_block
            ret c
            call s_objs_size                ; block 2: the objects as they are
            push bc
            call dp_in
            ld hl, G_OBJS
            ld de, D_OBJS
            ldir
            pop bc
            ld hl, D_OBJS
            call s_block
            ret c
            call s_object                   ; block 3
            ld hl, D_OBJECT
            ld bc, (s_olen)
            call s_block
            ret c
            ld a, (script_size)             ; block 4
            ld l, a
            ld h, 0
            add hl, hl
            ld b, h
            ld c, l
            ld hl, D_SCRIPT
            call s_block
            ret c
            call s_logics                   ; block 5
            ld hl, D_LOGICS
            jp s_block

; HL = bytes in the data page, BC = how many: a block (its length first)
s_block:
            push hl
            push bc
            call dp_in
            ld (D_LEN), bc
            ld hl, D_LEN
            ld bc, 2
            call s_write
            pop bc
            pop hl
            ret c
; HL, BC: written; carry if they weren't all
s_write:
            ld (s_want), bc
            ld a, F_WRITE
            ld (esx_fn), a
            ld a, (s_handle)
            call esx_call
            ret c
            ld hl, (s_want)
            or a
            sbc hl, bc
            ret z
            scf
            ret

; BC = the objects' bytes
s_objs_size:
            ld a, (agi_nobjs)
            ld l, a
            ld h, 0
            ld de, OBJ_SIZE
            call mul16
            ld b, h
            ld c, l
            ret

; OBJECT after its header, decrypted, into D_OBJECT with each item's room
; put in (DS:0969, [096Dh] bytes); s_olen = its length
s_object:
            call obj_open
            ld hl, (res_len)
            dec hl
            dec hl
            dec hl
            ld (s_olen), hl
            ld hl, 3
            call obj_seek
            ld hl, D_OBJECT
            ld bc, (s_olen)
so_byte:
            ld a, b
            or c
            jp z, so_rooms
            ld a, (pb_page)         ; (res_byte reads through slot 7 too)
            nextreg $57, a
            call obj_byte
            push af
            call dp_in
            pop af
            ld (hl), a
            inc hl
            dec bc
            jp so_byte
so_rooms:
            call dp_in
            ld a, (agi_nitems)
            or a
            ret z
            ld b, a
            ld hl, G_ITEMS
            ld de, D_OBJECT + 2
so_room:
            ld a, (hl)
            ld (de), a
            inc hl
            inc de
            inc de
            inc de
            djnz so_room
            ret

; AGI 1364h: the logics loaded, in the order they were, each with where
; it starts running; BC = the table's length. It starts as if the list's
; head (DS:096F) were an entry: 0, 0. (The 2 bytes after FFFFh are what
; was there before, as on the PC.)
s_logics:
            call dp_in
            ld hl, D_LOGICS
            xor a
            ld b, 4
sl_zero:
            ld (hl), a
            inc hl
            djnz sl_zero
            ld a, (lg_count)
            ld (s_n), a
            or a
            jp z, sl_end
            ld b, a
            ld iy, G_LOGICS
sl_each:
            ld a, (iy + LG_NUM)
            ld (hl), a
            inc hl
            ld (hl), 0
            inc hl
            ld e, (iy + LG_SCAN)    ; (from the logic's start here, after
            ld d, (iy + LG_SCAN + 1) ; its 2-byte header on the PC)
            dec de
            dec de
            ld (hl), e
            inc hl
            ld (hl), d
            inc hl
            ld de, LG_SIZE
            add iy, de
            djnz sl_each
sl_end:
            ld (hl), $FF
            inc hl
            ld (hl), $FF
            ld a, (s_n)
            add a, 2
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            ld b, h
            ld c, l
            ret

; ------------------------------------------------------------------ block 1: DS:0002-05E2

; the game's state into D_DS, at the PC's places
s_pack:
            call dp_in
            ld hl, G_VARS
            ld de, D_DS + $0009
            ld bc, 256
            ldir
            ld hl, G_FLAGS          ; flags: 8 to a byte, f0 in bit 7
            ld de, D_DS + $0109
            ld c, 32
sp_flags:
            xor a
            ld (de), a
            ld b, 8
sp_bit:
            ld a, (hl)              ; (0 or 1)
            rrca
            ex de, hl
            rl (hl)
            ex de, hl
            inc hl
            djnz sp_bit
            inc de
            dec c
            jp nz, sp_flags
            ld hl, agi_ticks
            ld de, D_DS + $0129
            ld bc, 4
            ldir
            ld a, (horizon)
            ld hl, D_DS + $012D
            call s_put
            ld de, block_box
            ld hl, D_DS + $0131
            ld b, 4
sp_block:
            ld a, (de)
            call s_put
            inc de
            djnz sp_block
            ld a, (player_control)
            ld hl, D_DS + $0139
            call s_put
            ld a, (picture_num)
            call s_put
            ld a, (block_on)
            call s_put
            ld a, (script_size)
            ld hl, D_DS + $0141
            call s_put
            ld a, (script_count)
            call s_put
            ld hl, G_KEYMAP
            ld de, D_DS + $0145
            ld bc, 39 * 4
            ldir
            ld hl, G_STRINGS
            ld de, D_DS + $020D
            ld bc, 24 * 40
            ldir
            ld hl, D_DS + $05CD     ; the text settings
            ld a, (attr_fg)
            call s_put
            ld a, (attr_bg)
            call s_put
            call s_cur_attr
            call s_put
            ld a, (input_on)
            call s_put
            ld a, (input_row)
            call s_put
            ld a, (cursor_char)
            call s_put
            ld a, (status_on)
            call s_put
            ld a, (status_row)
            call s_put
            ld a, (pic_row)
            call s_put
            ld a, (pic_end)
            call s_put
            ld a, (script_pushed)
            jp s_put
; A at HL as a word
s_put:
            ld (hl), a
            inc hl
            ld (hl), 0
            inc hl
            ret

; A = the PC's text attribute (AGI 773Ch, EGA): on the text screen
; background * 16 + colour; in graphics a background makes it 8Fh
s_cur_attr:
            ld a, (text_mode)
            or a
            jp z, sca_graphics
            ld a, (attr_bg)
            add a, a
            add a, a
            add a, a
            add a, a
            ld b, a
            ld a, (attr_fg)
            or b
            ret
sca_graphics:
            ld a, (attr_bg)
            or a
            ld a, $8F
            ret nz
            ld a, (attr_fg)
            ret

; and back from D_DS
s_unpack:
            call dp_in
            ld hl, D_DS + $0009
            ld de, G_VARS
            ld bc, 256
            ldir
            ld hl, D_DS + $0109
            ld de, G_FLAGS
            ld c, 32
su_flags:
            ld a, (hl)
            inc hl
            ld b, 8
su_bit:
            rla
            push af
            ld a, 0
            rla
            ld (de), a
            pop af
            inc de
            djnz su_bit
            dec c
            jp nz, su_flags
            ld hl, D_DS + $0129
            ld de, agi_ticks
            ld bc, 4
            ldir
            ld a, (D_DS + $012D)
            ld (horizon), a
            ld hl, D_DS + $0131
            ld de, block_box
            ld b, 4
su_block:
            ld a, (hl)
            ld (de), a
            inc hl
            inc hl
            inc de
            djnz su_block
            ld a, (D_DS + $0139)
            ld (player_control), a
            ld a, (D_DS + $013B)
            ld (picture_num), a
            ld a, (D_DS + $013D)
            ld (block_on), a
            ld a, (D_DS + $0141)
            ld (script_size), a
            ld hl, (D_DS + $0143)
            ld (script_count), hl
            ld hl, D_DS + $0145
            ld de, G_KEYMAP
            ld bc, 39 * 4
            ldir
            ld hl, D_DS + $020D
            ld de, G_STRINGS
            ld b, 24
su_string:
            push bc
            ld bc, 39
            ldir
            xor a
            ld (de), a
            inc hl
            inc de
            pop bc
            djnz su_string
            ld a, (D_DS + $05CD)
            and $0F
            ld (attr_fg), a
            ld a, (D_DS + $05CF)
            and $0F
            ld (attr_bg), a
            ld a, (D_DS + $05D3)
            ld (input_on), a
            ld a, (D_DS + $05D5)
            ld (input_row), a
            ld a, (D_DS + $05D7)
            ld (cursor_char), a
            ld a, (D_DS + $05D9)
            ld (status_on), a
            ld a, (D_DS + $05DB)
            ld (status_row), a
            ld a, (D_DS + $05DD)
            ld (pic_row), a
            ld a, (D_DS + $05DF)
            ld (pic_end), a
            ld hl, (D_DS + $05E1)
            ld (script_pushed), hl
            call attr_apply
            ; the objects: as saved, but what pointed into the PC's memory
            ; gets a stand-in that isn't 0 (the real ones come back when
            ; the views are set again below)
            call dp_in
            ld a, (agi_nobjs)
            or a
            jp z, su_items
            ld b, a
            ld hl, D_OBJS
            ld ix, G_OBJS
su_obj:
            push bc
            push ix
            pop de
            ld bc, OBJ_SIZE
            ldir
            ld a, (ix + O_VIEW_OFS)
            or (ix + O_VIEW_OFS + 1)
            jp z, su_v0
            ld a, (ix + O_VIEW)
            inc a
su_v0:
            ld (ix + O_VIEW_OFS), a
            ld (ix + O_VIEW_OFS + 1), 0
            ld a, (ix + O_LOOP_OFS)
            or (ix + O_LOOP_OFS + 1)
            jp z, su_l0
            ld a, (ix + O_LOOP)
            inc a
su_l0:
            ld (ix + O_LOOP_OFS), a
            ld (ix + O_LOOP_OFS + 1), 0
            ld e, (ix + O_CEL_OFS)
            ld d, (ix + O_CEL_OFS + 1)
            ld a, d
            or e
            jp z, su_c0
            ld a, 1
su_c0:
            ld (ix + O_CEL_OFS), a
            ld (ix + O_CEL_OFS + 1), 0
            push hl
            ld l, (ix + O_PREV_CEL)
            ld h, (ix + O_PREV_CEL + 1)
            ld a, h
            or l
            jp z, su_p
            or a
            sbc hl, de
            ld hl, $FFFF
            jp nz, su_p
            ld l, (ix + O_CEL_OFS)
            ld h, 0
su_p:
            ld (ix + O_PREV_CEL), l
            ld (ix + O_PREV_CEL + 1), h
            pop hl
            ld (ix + O_BLIT), 0
            ld (ix + O_BLIT + 1), 0
            ld de, OBJ_SIZE
            add ix, de
            pop bc
            djnz su_obj
su_items:
            ld a, (agi_nitems)
            or a
            ret z
            ld b, a
            ld hl, D_OBJECT + 2
            ld de, G_ITEMS
su_item:
            ld a, (hl)
            ld (de), a
            inc hl
            inc hl
            inc hl
            inc de
            djnz su_item
            ret

; ------------------------------------------------------------------ restore.game (AGI 2512h)

; carry if a game was restored (the logics stop, as for new.room)
s_restore:
            call s_begin
            ld a, 'r'
            call s_dialog
            or a
            jp z, sr_end
            ld hl, $0D2C            ; "About to restore the game..."
            call s_confirm
            or a
            jp z, sr_end
            ld hl, s_file
            call s_host_path
            ld a, F_OPEN
            ld (esx_fn), a
            ld a, '*'
            ld b, $01
            ld hl, D_NAME
            call esx_call
            jp c, sr_cant
            ld (s_handle), a
            call s_read_all
            push af
            call s_close
            pop af
            jp nc, sr_ok
            ld hl, $0D7F            ; "Error in restoring game. Press ENTER to quit."
            call s_fmt
            call s_print
            ld a, 1                 ; AGI 02AEh
            ld (agi_quit), a
            jp sr_end
sr_cant:
            ld hl, s_file
            ld (s_args), hl
            ld hl, $0D6B            ; "Can't open file:"
            call s_fmt
            call s_print
sr_end:
            call s_end
            or a
            ret
sr_ok:
            call s_unpack
            ld a, (agi_machine)
            ld (G_VARS + V_COMPUTER), a
            ld a, (agi_display)
            ld (G_VARS + V_MONITOR), a
            ld a, (agi_machine)
            or a
            ld a, 1
            jp z, sr_pc
            ld (G_FLAGS + F_LOGIC0), a
            ld a, 3
sr_pc:
            ld (G_VARS + V_SOUND), a
            call s_reload           ; AGI 6755h
            call ctrl_clear         ; AGI 4C23h
            ld a, 1
            ld (G_FLAGS + F_RESTORED), a
            call menu_enable_all    ; AGI 9247h
            call s_end
            scf
            ret

; the file open: read into the data page; carry if it isn't right
s_read_all:
            ld hl, D_HDR            ; (the description)
            ld bc, 31
            call s_read
            ret c
            ld hl, D_DS + 2
            ld de, $05E1
            call s_get_block
            ret c
            call s_objs_size
            ld d, b
            ld e, c
            ld hl, D_OBJS
            call s_get_block
            ret c
            call obj_open
            ld de, (res_len)
            dec de
            dec de
            dec de
            ld hl, D_OBJECT
            call s_get_block
            ret c
            ld hl, D_SCRIPT
            ld de, 512
            call s_get_block
            ret c
            ld hl, D_LOGICS
            ld de, 1028
; HL = where, DE = the most it may be: a block; carry if it can't be read
; (or is longer: the PC would read on past the end)
s_get_block:
            push hl
            push de
            ld hl, D_LEN
            ld bc, 2
            call s_read
            pop de
            pop hl
            ret c
            ld bc, (D_LEN)
            push hl
            ex de, hl
            or a
            sbc hl, bc
            pop hl
            ret c
; HL, BC: read; carry if not all of it came
s_read:
            ld (s_want), bc
            ld a, F_READ
            ld (esx_fn), a
            ld a, (s_handle)
            call esx_call
            ret c
            ld hl, (s_want)
            or a
            sbc hl, bc
            ret z
            scf
            ret

; AGI 6755h: after a restore, load and draw again what the script says,
; then put the objects back on the screen
s_reload:
            call sound_stop         ; AGI 516Ch
            call logics_forget      ; AGI 10D0h (logic 0 stays)
            call res_forget
            xor a                   ; AGI 6F97h
            ld (script_on), a
            ld a, (agi_nobjs)
            ld (s_n), a
            or a
            jp z, sr_forget
            ld b, a
            ld ix, G_OBJS
            ld hl, s_was
sr_obj1:
            ld a, (ix + O_X)        ; (the PC keeps x in num, the flags in x)
            ld (ix + O_NUM), a
            ld a, (ix + O_FLAGS)
            ld (hl), a
            inc hl
            ld a, (ix + O_FLAGS + 1)
            ld (hl), a
            inc hl
            bit 6, (ix + O_FLAGS)   ; OF_ANIMATED
            jp z, sr_obj1_next
            res 0, (ix + O_FLAGS)   ; OF_DRAWN
            set 4, (ix + O_FLAGS)   ; OF_UPDATE
sr_obj1_next:
            ld de, OBJ_SIZE
            add ix, de
            djnz sr_obj1
sr_forget:
            call objs_forget        ; AGI 1485h
            xor a
            ld (pic_shown), a
            ld (s_i), a
sr_entry:                           ; AGI 67AEh
            ld a, (script_count)
            ld b, a
            ld a, (s_i)
            cp b
            jp nc, sr_objects
            call s_entry            ; B = type, C = number
            ld hl, s_i
            inc (hl)
            ld a, b
            cp 9
            jp nc, sr_entry
            ld hl, sr_types
            add a, a
            ld e, a
            ld d, 0
            add hl, de
            ld e, (hl)
            inc hl
            ld d, (hl)
            ex de, hl
            ld a, c
            jp (hl)
sr_types:   dw sr_logic, sr_view, sr_pic, sr_sound, sr_draw, sr_add, sr_discard_pic, sr_discard_view, sr_overlay

sr_logic:
            ld (s_num), a
            ld hl, logic_load
            call ov_res_call
            jp c, sr_entry
            ld a, (s_num)           ; where it starts: from the table (the
            ld c, a                 ; walk starts at the made-up first entry)
            call dp_in
            ld hl, D_LOGICS
sr_scan:
            ld e, (hl)
            inc hl
            ld d, (hl)
            inc hl
            ld a, d
            and e
            inc a
            jp z, sr_entry          ; (FFFFh: not there)
            ld a, d
            or a
            jp nz, sr_scan_next
            ld a, e
            cp c
            jp nz, sr_scan_next
            ld e, (hl)
            inc hl
            ld d, (hl)
            inc de
            inc de
            ld (iy + LG_SCAN), e
            ld (iy + LG_SCAN + 1), d
            jp sr_entry
sr_scan_next:
            inc hl
            inc hl
            jp sr_scan
sr_view:
            ld hl, view_load
            call ov_res_call
            jp sr_entry
sr_pic:
            ld hl, pic_load
            call ov_res_call
            jp sr_entry
sr_sound:
            call sound_load
            jp sr_entry
sr_draw:
            ld (c_args), a
            xor a
            ld hl, pic_show
            call ov_res_call
            jp sr_entry
sr_overlay:
            ld (c_args), a
            ld a, 1
            ld hl, pic_show
            call ov_res_call
            jp sr_entry
sr_add:                             ; the next three: view, loop, cel, x, y, priority
            ld a, (s_i)
            add a, 2
            ld b, a
            ld a, (script_count)
            dec a
            cp b                    ; (all three there? else only skipped)
            jp c, sr_add_skip
            ld hl, c_args
            ld b, 3
sr_add_args:
            push bc
            push hl
            call s_entry
            ld hl, s_i
            inc (hl)
            pop hl
            ld (hl), b
            inc hl
            ld (hl), c
            inc hl
            pop bc
            djnz sr_add_args
            ld hl, add_to_pic
            call ov_res_call
            jp sr_entry
sr_add_skip:
            ld a, (s_i)
            add a, 3
            ld (s_i), a
            jp sr_entry
sr_discard_pic:
            ld (s_num), a
            ld hl, G_PIC_IN
            call bit_of
            jp z, sr_entry
            ld hl, objs_erase_all
            call ov_res_call
            ld a, (s_num)
            ld hl, G_PIC_IN
            call bit_of
            ld a, b
            cpl
            and (hl)
            ld (hl), a
            ld hl, objs_draw_all
            call ov_res_call
            jp sr_entry
sr_discard_view:
            ld hl, view_discard
            call ov_res_call
            jp sr_entry

sr_objects:
            ld a, 1                 ; AGI 6FA6h
            ld (script_on), a
            ld a, (s_n)             ; AGI 6863h
            or a
            jp z, sr_done
            ld ix, G_OBJS
            ld hl, s_was
            xor a
            ld (s_i), a
sr_obj2:
            ld (s_was_at), hl
            ld a, (ix + O_NUM)
            ld (ix + O_X), a
            ld (ix + O_X + 1), 0
            ld a, (s_i)
            ld (ix + O_NUM), a
            ld a, (ix + O_VIEW)
            ld hl, G_VIEW_IN
            call bit_of
            jp z, sr_flags
            ld l, (ix + O_PREV_CEL) ; (the stand-ins: see s_unpack)
            ld h, (ix + O_PREV_CEL + 1)
            ld e, (ix + O_CEL_OFS)
            ld d, (ix + O_CEL_OFS + 1)
            or a
            sbc hl, de
            ld a, h
            or l
            ld (s_same), a
            ld a, (ix + O_VIEW)
            ld hl, obj_set_view
            call ov_res_call
            ld a, (s_same)
            or a
            jp nz, sr_flags
            ld a, (ix + O_CEL_OFS)
            ld (ix + O_PREV_CEL), a
            ld a, (ix + O_CEL_OFS + 1)
            ld (ix + O_PREV_CEL + 1), a
sr_flags:
            ld hl, (s_was_at)
            ld a, (hl)
            bit 6, a                ; animated?
            jp z, sr_obj2_next
            bit 0, a                ; drawn?
            jp z, sr_not_drawn
            ld hl, obj_draw
            call ov_res_call
            ld a, (ix + O_MOTION)
            cp 2
            jp nz, sr_not_drawn
            ld (ix + O_PARM + 2), $FF
sr_not_drawn:
            ld hl, (s_was_at)
            ld a, (hl)
            and OF_UPDATE | OF_DRAWN
            cp OF_DRAWN
            jp nz, sr_was
            ld hl, obj_stop_update
            call ov_res_call
sr_was:
            ld hl, (s_was_at)
            ld a, (hl)
            ld (ix + O_FLAGS), a
            inc hl
            ld a, (hl)
            ld (ix + O_FLAGS + 1), a
sr_obj2_next:
            ld hl, (s_was_at)
            inc hl
            inc hl
            ld de, OBJ_SIZE
            add ix, de
            ld a, (s_i)
            inc a
            ld (s_i), a
            ld b, a
            ld a, (s_n)
            cp b
            jp nz, sr_obj2
sr_done:
            call input_cancel       ; AGI 3726h
            call text_picture_shown ; AGI 547Eh: the picture on the screen
            ld a, 1
            ld (pic_shown), a
            call show_picture
            call text_status_update ; AGI 34BDh
            jp text_input_redraw    ; AGI 38D7h

; script entry s_i: B = its type, C = its number
s_entry:
            call dp_in
            ld a, (s_i)
            ld l, a
            ld h, 0
            add hl, hl
            ld de, D_SCRIPT
            add hl, de
            ld b, (hl)
            inc hl
            ld c, (hl)
            ret

; ------------------------------------------------------------------ the screens (AGI 851Eh)

; A = 's' or 'r': the directory, then the slot (and for a save, its
; description). A = the slot (0: none); s_file its name.
s_dialog:
            ld (s_what), a
            ld a, (attr_fg)         ; AGI 78C2h
            ld (s_fg), a
            ld a, (attr_bg)
            ld (s_bg), a
            call sound_stop
            ld b, 0
            ld a, 15
            call text_set_attr
            ld a, F_MKDIR           ; (\SIERRA, if it isn't there)
            ld (esx_fn), a
            call dp_in
            ld hl, sd_sierra
            ld de, D_NAME
            ld bc, 7
            ldir
            ld a, '*'
            ld hl, D_NAME
            call esx_call
            call s_dir_prompt
            or a
            jp z, sd_out
            ; (AGI 85DCh asks for the save disk when the directory is on a
            ; floppy drive: this machine has only C:)
            call s_pick_slot
            or a
            jp z, sd_out
            ld (s_slot), a
            ld a, (s_what)
            cp 's'
            jp nz, sd_name
            ld hl, $1BA0            ; "How would you like to describe this saved game?"
            call s_fmt
            ld hl, s_desc
            call s_edit_box
            or a
            jp z, sd_out
sd_name:
            ld a, (s_slot)
            call s_make_name
            ld a, (s_slot)
sd_out:
            push af
            ld a, (s_fg)            ; AGI 78FCh
            ld b, a
            ld a, (s_bg)
            call text_set_attr
            pop af
            ret
sd_sierra:  db "sierra", 0

; AGI 863Eh: the directory typed until there is one; A = 1 (0: Esc)
s_dir_prompt:
            ld a, (s_dir)
            or a
            call z, s_cur_dir
sdp_ask:
            ld hl, $132F            ; (For example, "B:" or "C:\savegame")
            ld de, WINDOW
            add hl, de
            ld (s_args), hl
            ld a, (s_what)
            cp 's'
            ld hl, $1978            ; "SAVE GAME ... On which disk or in which directory ..."
            jp z, sdp_msg
            ld hl, $19D6            ; "RESTORE GAME ..."
sdp_msg:
            call s_fmt
            ld hl, s_dir
            call s_edit_box
            or a
            ret z
            call s_dir_exists
            ld a, 1
            ret nc
            ld hl, s_dir
            ld (s_args), hl
            ld hl, $1C12            ; "There is no directory named ..."
            call s_fmt
            call s_print
            or a
            ret z
            jp sdp_ask

; AGI 5CEAh: "\SIERRA" (the current directory) into s_dir
s_cur_dir:
            ld hl, scd_text
            ld de, s_dir
            jp str_copy
scd_text:   db $5C, "SIERRA", 0

; AGI 5B15h: is there a directory s_dir (tidied in place)? Carry if not
s_dir_exists:
            ld hl, s_dir
sde_sp:
            ld a, (hl)
            cp ' '
            jp nz, sde_text
            inc hl
            jp sde_sp
sde_text:
            ld (s_at), hl
            call str_len            ; B = its length
            ld a, b
            or a
            jp nz, sde_len
            ld hl, scd_text
            ld de, (s_at)
            call str_copy
            ld hl, (s_at)
            call str_len
sde_len:
            ld a, b
            ld (s_n), a
            ld hl, (s_at)           ; a slash at the end goes (unless it's all)
            ld e, a
            ld d, 0
            add hl, de
            dec hl
            ld a, (hl)
            call s_is_slash
            jp nz, sde_drive
            ld a, b
            cp 1
            jp z, sde_drive
            ld (hl), 0
            dec b
            ld a, b
            ld (s_n), a
sde_drive:
            ld hl, (s_at)
            ld a, (s_n)
            cp 1
            jp nz, sde_d2
            ld a, (hl)
            call s_is_slash
            ret z                   ; "\": the top
sde_d2:
            inc hl
            ld a, (hl)
            cp ':'
            jp nz, sde_look         ; (no drive: C:)
            dec hl
            ld a, (hl)
            or $20
            cp 'c'
            scf
            ret nz                  ; (the pretend machine has only C:)
            ld a, (s_n)
            cp 2
            ret z                   ; "C:"
sde_look:
            ld hl, (s_at)
            call s_host_path
            ld a, F_OPENDIR
            ld (esx_fn), a
            ld a, '*'
            ld b, 0                 ; (8.3 names: only whether it's there)
            ld hl, D_NAME
            call esx_call
            ret c
            ld (s_handle), a
            call s_close
            or a
            ret

; Z if A is \ or /
s_is_slash:
            cp $5C
            ret z
            cp '/'
            ret

; HL = a DOS name: the file for esxDOS at D_NAME, from LSL1's folder
; (C:\ is the folder; a name without a \ first is in SIERRA)
s_host_path:
            call dp_in
            ld de, D_NAME
shp_sp:
            ld a, (hl)
            cp ' '
            jp nz, shp_drive
            inc hl
            jp shp_sp
shp_drive:
            or a
            jp z, shp_rel
            inc hl
            ld a, (hl)
            dec hl
            cp ':'
            jp nz, shp_rel
            inc hl
            inc hl
shp_rel:
            ld a, (hl)
            call s_is_slash
            jp nz, shp_cwd
            inc hl                  ; (from the top: the folder itself)
            jp shp_copy
shp_cwd:
            push hl
            ld hl, sd_sierra
            ld bc, 6
            ldir
            pop hl
            ld a, (hl)
            or a
            jp z, shp_copy
            ld a, '/'
            ld (de), a
            inc de
shp_copy:
            ld a, (hl)
            inc hl
            call s_is_slash
            jp nz, shp_lower
            ld a, '/'
shp_lower:
            call s_lower
            ld (de), a
            inc de
            or a
            jp nz, shp_copy
            ret

s_lower:
            cp 'A'
            ret c
            cp 'Z' + 1
            ret nc
            add a, 32
            ret

; AGI 5AABh: A = a slot: s_file = the directory, the game id, "sg.", the
; slot, in small letters (AGI 4FC7h)
s_make_name:
            ld (s_num), a
            ld hl, s_dir
            ld de, s_file
            call str_copy           ; (DE at its 0)
            ld hl, s_dir
            call str_len
            ld a, b
            or a
            jp z, smn_id
            ld a, (de)              ; (DE: past it)
            dec de
            ld a, (de)
            inc de
            call s_is_slash
            jp z, smn_id
            ld hl, s_dir            ; \ unless the directory has a /
            ld c, $5C
smn_look:
            ld a, (hl)
            inc hl
            or a
            jp z, smn_sep
            cp '/'
            jp nz, smn_look
            ld c, a
smn_sep:
            ld a, c
            ld (de), a
            inc de
smn_id:
            call dp_in
            ld hl, D_DS + 2
            ld b, 7
smn_id_copy:
            ld a, (hl)
            or a
            jp z, smn_sg
            ld (de), a
            inc hl
            inc de
            djnz smn_id_copy
smn_sg:
            ld hl, smn_text
            ld bc, 3
            ldir
            ld a, (s_num)
            cp 10
            jp c, smn_digit
            sub 10
            ld b, a
            ld a, '1'
            ld (de), a
            inc de
            ld a, b
smn_digit:
            add a, '0'
            ld (de), a
            inc de
            xor a
            ld (de), a
            ld hl, s_file
smn_lower:
            ld a, (hl)
            or a
            ret z
            call s_lower
            ld (hl), a
            inc hl
            jp smn_lower
smn_text:   db "sg."

; AGI 874Dh: the slots: A = the one picked (1-12; 0: none, or Esc).
; Saving lists all 12, restoring only those with a game of this one.
; The highlight starts on the newest.
s_pick_slot:
            xor a
            ld (s_count), a
            ld (s_sel), a
            ld hl, 0
            ld (s_best), hl
            ld (s_best + 2), hl
            ld a, 1
            ld (s_num2), a
sps_slot:
            ld a, (s_count)
            ld (s_k), a
            call s_slot_entry       ; HL: entry s_k's description
            ld a, (s_num2)
            call s_slot_read
            jp c, sps_none
            call s_newer
            jp nc, sps_kept
            ld a, (s_k)
            ld (s_sel), a
sps_kept:
            ld hl, s_count
            inc (hl)
            jp sps_next
sps_none:
            ld a, (s_what)
            cp 's'
            jp nz, sps_next
            ld hl, s_count          ; (an empty slot for a save)
            inc (hl)
sps_next:
            ld hl, s_num2
            inc (hl)
            ld a, (hl)
            cp 13
            jp c, sps_slot
            ld a, (s_count)
            or a
            jp nz, sps_list
            ld hl, s_dir
            ld (s_args), hl
            ld hl, $1BD2            ; "There are no games to restore in ..."
            call s_fmt
            call s_print
            xor a
            ret
sps_list:
            ld a, (s_what)
            cp 's'
            ld hl, $1A9E            ; "Use the arrow keys to select the slot ..."
            jp z, sps_msg
            ld hl, $1B22            ; "... the game which you wish to restore ..."
sps_msg:
            call s_fmt
            ld a, (s_count)
            add a, 5
            ld c, a
            ld a, 34
            ld b, 1
            call s_window
            ld a, (win_row)
            add a, 5
            ld (s_top), a
            xor a
            ld (s_k), a
sps_show:
            call s_slot_entry
            ld (s_args), hl
            ld hl, $1874            ; " - %s"
            call s_fmt
            ld a, (s_top)
            ld b, a
            ld a, (s_k)
            add a, b
            ld b, a
            ld a, (win_col)
            ld c, a
            ld hl, s_text
            call put_text
            ld hl, s_k
            inc (hl)
            ld a, (s_count)
            cp (hl)
            jp nz, sps_show
sps_pick:
            ld a, $1A               ; AGI 8B87h: the arrow
            call s_mark
sps_wait:
            call event_get          ; AGI 4529h
            jp nz, sps_event
            call agi_stopped
            jp nz, sps_esc
            ld a, 1
            call agi_wait
            jp sps_wait
sps_event:
            ld a, (hl)
            inc hl
            ld e, (hl)
            inc hl
            ld d, (hl)
            cp EV_KEY
            jp nz, sps_dir
            ld a, d
            or a
            jp nz, sps_wait
            ld a, e
            cp $1B
            jp z, sps_esc
            cp $0D
            jp nz, sps_wait
            ld a, (s_sel)           ; Enter: that one
            ld (s_k), a
            call s_slot_entry
            ld de, s_desc
            call str_copy
            call text_close_window
            ld a, (s_k)
            ld e, a
            ld d, 0
            ld hl, s_nums
            add hl, de
            ld a, (hl)
            ret
sps_esc:
            call text_close_window
            xor a
            ret
sps_dir:
            cp EV_DIR
            jp nz, sps_wait
            ld a, e
            cp 1
            jp z, sps_up
            cp 5
            jp nz, sps_wait
            ld a, ' '               ; AGI 8BA7h
            call s_mark
            ld a, (s_count)
            ld b, a
            ld a, (s_sel)
            inc a
            cp b
            jp c, sps_to
            xor a
            jp sps_to
sps_up:
            ld a, ' '
            call s_mark
            ld a, (s_sel)
            or a
            jp nz, sps_up_dec
            ld a, (s_count)
sps_up_dec:
            dec a
sps_to:
            ld (s_sel), a
            jp sps_pick
; A = a letter beside the highlighted slot
s_mark:
            push af
            ld a, (s_top)
            ld b, a
            ld a, (s_sel)
            add a, b
            ld b, a
            ld a, (win_col)
            ld c, a
            pop af
            jp text_char

; HL = slot entry s_k's description (s_slots, 32 bytes each)
s_slot_entry:
            ld a, (s_k)
            ld l, a
            ld h, 0
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ld de, s_slots
            add hl, de
            ret

; AGI 8AD8h: A = a slot: is it a save of this game? Its description to
; entry s_k (empty if not, and carry), its number and its date
s_slot_read:
            ld (s_num), a
            call s_slot_entry
            ld (hl), 0
            ld a, (s_k)
            ld e, a
            ld d, 0
            ld hl, s_nums
            add hl, de
            ld a, (s_num)
            ld (hl), a
            call s_make_name
            ld hl, s_file
            call s_host_path
            ld a, F_OPEN
            ld (esx_fn), a
            ld a, '*'
            ld b, $01
            ld hl, D_NAME
            call esx_call
            ret c
            ld (s_handle), a
            ld hl, D_HDR            ; the description, a length, the game id
            ld b, 40
            xor a
ssr_zero:
            ld (hl), a
            inc hl
            djnz ssr_zero
            ld hl, D_HDR
            ld bc, 40
            call s_read
            push af
            ld a, F_FSTAT
            ld (esx_fn), a
            ld a, (s_handle)
            ld hl, D_STAT
            call esx_call
            call s_close
            pop af
            ret c
            call dp_in
            ld hl, D_HDR + 33       ; the same game id?
            ld de, D_DS + 2
            ld b, 7
ssr_id:
            ld a, (de)
            cp (hl)
            scf
            ret nz
            or a
            jp z, ssr_same
            inc hl
            inc de
            djnz ssr_id
ssr_same:
            ld hl, D_STAT + 3       ; its date
            ld de, s_date
            ld bc, 4
            ldir
            call s_slot_entry
            ex de, hl
            ld hl, D_HDR
            ld bc, 31
            ldir
            xor a
            ld (de), a
            ret

; carry if s_date is newer than s_best (and it's the best now): the date
; (high word) then the time
s_newer:
            ld hl, (s_best + 2)
            ld de, (s_date + 2)
            or a
            sbc hl, de
            jp c, sn_yes
            ret nz
            ld hl, (s_best)
            ld de, (s_date)
            or a
            sbc hl, de
            ret nc
sn_yes:
            ld hl, (s_date)
            ld (s_best), hl
            ld hl, (s_date + 2)
            ld (s_best + 2), hl
            scf
            ret

; AGI 2753h-2789h / 2512h-254Fh: HL = "About to save / restore ...":
; it with the description, the file and "Press ENTER to continue..." in
; a box, then Enter (A = 1) or Esc (0). The box stays up.
s_confirm:
            push hl
            ld hl, s_desc
            ld (s_args), hl
            ld hl, s_file
            ld (s_args + 2), hl
            ld hl, WINDOW + $0C31
            ld (s_args + 4), hl
            pop hl
            call s_fmt
            ld a, 35
            ld b, 0
            ld c, 0
            call s_window
            jp key_wait_enter_esc

; AGI 86CDh: s_text in a box 31 wide with, on its last row, a black field
; where the text at HL is edited (30 letters at most). A = 1 for Enter
s_edit_box:
            ld (s_edst), hl
            ld a, 31
            ld b, 1
            ld c, 0
            call s_window
            ld a, (win_row)         ; DS:0D23
            ld b, a
            ld a, (win_lines)
            add a, b
            dec a
            ld (s_rect), a
            ld (s_rect + 2), a
            ld a, (win_col)         ; DS:0D21
            ld (s_rect + 1), a
            add a, 30
            ld (s_rect + 3), a
            xor a
            ld (s_rect + 4), a
            ld hl, s_rect
            call tcr_from
            ld a, (attr_fg)         ; AGI 78C2h
            ld (s_efg), a
            ld a, (attr_bg)
            ld (s_ebg), a
            ld b, 15
            xor a
            call text_set_attr
            call s_edit
            push af
            ld a, (s_efg)           ; AGI 78FCh
            ld b, a
            ld a, (s_ebg)
            call text_set_attr
            call text_close_window
            pop af
            ret

; AGI 0DA9h: the text at (s_edst), shown at row s_rect, column s_rect + 1,
; edited a key at a time. A = 1 for Enter (kept), 0 for Esc
s_edit:
            ld hl, (s_edst)
            ld de, s_line
            ld b, 30
se_copy:
            ld a, (hl)
            ld (de), a
            or a
            jp z, se_copied
            inc hl
            inc de
            djnz se_copy
            xor a
            ld (de), a
se_copied:
            ld hl, s_line
            call str_len
            ld a, b
            ld (s_len), a
            ld a, (s_rect)
            ld b, a
            ld a, (s_rect + 1)
            ld c, a
            ld hl, s_line
            call put_text
se_key:
            ld a, (cursor_char)     ; AGI 37F7h
            call se_at_end
            call key_wait_any       ; HL: the key
            ld (s_key), hl
            ld a, ' '               ; AGI 382Eh
            call se_at_end
            call agi_stopped
            jp nz, se_esc
            ld hl, (s_key)
            ld a, h
            or a
            jp nz, se_letter
            ld a, l
            cp 3
            jp z, se_clear
            cp $18
            jp z, se_clear
            cp 8
            jp z, se_back
            cp $0D
            jp z, se_enter
            cp $1B
            jp z, se_esc
se_letter:
            ld a, (s_len)
            cp 30
            jp nc, se_key
            ld b, a
            ld a, (s_rect + 1)
            add a, b
            cp 40
            jp nc, se_key
            ld c, a
            ld e, b
            ld d, 0
            ld hl, s_line
            add hl, de
            ld a, (s_key)
            ld (hl), a
            inc hl
            ld (hl), 0
            ld hl, s_len
            inc (hl)
            ld a, (s_rect)
            ld b, a
            ld a, (s_key)
            call text_char
            jp se_key
se_clear:
            ld a, (s_len)
            or a
            jp z, se_key
            call se_rub
            jp se_clear
se_back:
            ld a, (s_len)
            or a
            call nz, se_rub
            jp se_key
se_enter:
            ld hl, s_line
            ld de, (s_edst)
            call str_copy
            ld a, 1
            ret
se_esc:
            xor a
            ret
; the last letter rubbed out
se_rub:
            ld hl, s_len
            dec (hl)
            ld e, (hl)
            ld d, 0
            ld hl, s_line
            add hl, de
            ld (hl), 0
            ld a, ' '
; A = a letter just past the text (if there is a cursor letter and room)
se_at_end:
            ld e, a
            ld a, (cursor_char)
            or a
            ret z
            ld a, (s_len)
            ld b, a
            ld a, (s_rect + 1)
            add a, b
            cp 40
            ret nc
            ld c, a
            ld a, (s_rect)
            ld b, a
            ld a, e
            jp text_char

; s_text in a box: A = its width, B = 1 to make it that wide (and, if
; C isn't 0, C rows high) whatever the text needs (AGI 1D96h)
s_window:
            ld (s_w), a
            ld a, b
            ld (s_force), a
            ld a, c
            ld (s_rows), a
            ld a, (window_open)
            or a
            call nz, text_close_window
            call dirty_show
            ld hl, s_text
            ld a, (s_w)
            call msg_format
            ld a, (fmt_lines)
            cp 21
            jp c, sw_lines
            ld a, 20
sw_lines:
            ld (win_lines), a
            ld a, (fmt_width)
            ld (win_width), a
            ld a, (s_force)
            or a
            jp z, sw_place
            ld a, (s_w)
            ld (win_width), a
            ld a, (s_rows)
            or a
            jp z, sw_place
            ld (win_lines), a
sw_place:
            ld bc, $FFFF
            jp wo_place

; s_text in a message box, waiting for Enter (A = 1) or Esc (0)
s_print:
            ld hl, s_text
            ld bc, $FFFF
            ld a, $FF
            jp text_print

; HL = DS:xxxx, a text of the PC interpreter's: into s_text with each %s
; the next of s_args (pointers; one may be WINDOW + DS:xxxx)
s_fmt:
            ld a, (ds_page)
            nextreg $57, a
            ld de, WINDOW
            add hl, de
            ld de, s_text
            ld ix, s_args
sf_next:
            ld a, (hl)
            inc hl
            cp '%'
            jp nz, sf_put
            ld a, (hl)
            cp 's'
            ld a, '%'
            jp nz, sf_put
            inc hl
            push hl
            ld l, (ix + 0)
            ld h, (ix + 1)
            inc ix
            inc ix
sf_arg:
            ld a, (hl)
            or a
            jp z, sf_arg_end
            ld (de), a
            inc hl
            inc de
            jp sf_arg
sf_arg_end:
            pop hl
            jp sf_next
sf_put:
            ld (de), a
            inc de
            or a
            jp nz, sf_next
            ret

; ------------------------------------------------------------------ the overlay's own variables

s_what:     db 0
s_esc:      db 0
s_fg:       db 0
s_bg:       db 0
s_efg:      db 0
s_ebg:      db 0
s_handle:   db 0
s_want:     dw 0
s_olen:     dw 0
s_slot:     db 0
s_num:      db 0
s_num2:     db 0
s_n:        db 0
s_i:        db 0
s_k:        db 0
s_same:     db 0
s_was_at:   dw 0
s_at:       dw 0
s_count:    db 0
s_sel:      db 0
s_top:      db 0
s_w:        db 0
s_force:    db 0
s_rows:     db 0
s_len:      db 0
s_key:      dw 0
s_edst:     dw 0
s_rect:     ds 5
s_date:     ds 4
s_best:     ds 4
s_args:     ds 6
s_dir:      ds 32                   ; DS:1958: the directory typed
s_desc:     ds 32                   ; DS:1C62: the description
s_file:     ds 80                   ; DS:1C82: the file, as a DOS name
s_line:     ds 41
s_was:      ds MAX_OBJS * 2         ; the objects' flags before a restore
s_nums:     ds 12                   ; each slot listed: its number
s_slots:    ds 12 * 32              ; and its description
s_text:     ds 600
s_tmp:      ds 256
ov_end:
