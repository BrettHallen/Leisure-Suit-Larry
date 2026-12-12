; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; agi.asm: the interpreter's start, its main loop, its timer and random
; numbers: a Z80 port of AGI v2.917's main loop (AGI 0150h), its event
; handling (AGI 357Ch), its timer (AGI 845Ah, 8485h, 7E35h) and random
; numbers (AGI 70F9h). Remake_SDL3/src/core/agi.c is the same in C; the
; addresses (AGI xxxxh) are the PC interpreter's, as Original_IBM's
; docs/interpreter.md lists them.
;
; What the interpreter needs from the machine is in host_*: keys, time and
; waiting (host.asm). The checks (test/lockstep.py) stop the program there
; and stand in for them, so it gets exactly the keys and time the PC
; interpreter got under Original_IBM/tools/agisim.py, and compare the two
; cycle by cycle.

; the error codes (agi_fail: A = the code, B = what it was about)
E_COMMAND   EQU 1               ; a command that isn't done yet (B: its number)
E_TEST      EQU 2               ; a test there's no such
E_LOGIC     EQU 3               ; a logic that isn't there (B: its number)
E_OBJECT    EQU 4               ; an object out of range
E_VIEW      EQU 5               ; a view that isn't loaded or there
E_LOOP      EQU 6               ; set.loop: no such loop (or no view)
E_CEL       EQU 7               ; set.cel: no such cel (or no view)
E_PICTURE   EQU 8               ; a picture that isn't loaded or there
E_SOUND     EQU 9               ; a sound that isn't loaded or there
E_LOGICS    EQU 10              ; too many logics loaded at once
E_ITEM      EQU 11              ; an inventory item out of range
E_STRING    EQU 12              ; a string out of range
E_DIV       EQU 13              ; a division by 0
E_BLIT      EQU 14              ; no room left to save what's under objects
E_SCRIPT    EQU 16              ; the script is full (error 11 on the PC; B: script.size)
E_NO_KEY    EQU 15              ; (the checks) waiting for a key that never came

; A = the error, B = what it was about: noted, if it's the first
agi_fail:
            push hl
            ld hl, agi_error
            inc (hl)
            dec (hl)
            jp nz, af_had
            ld (hl), a
            ld a, b
            ld (agi_error + 1), a
af_had:
            pop hl
            ret

; NZ if something failed (or the game quit): stop what's running
agi_stopped:
            ld a, (agi_error)
            or a
            ret nz
            ld a, (agi_quit)
            or a
            ret

; ------------------------------------------------------------------ the start

; once, after the game's files are in: carry (and agi_error) if it can't start
agi_init:
            ld hl, G_VARS           ; all the state to 0
            ld de, G_VARS + 1
            ld bc, G_END - G_VARS - 1
            ld (hl), 0
            ldir
            ld hl, BUF              ; the picture: black, priority 4 (AGI 518Fh)
            ld de, BUF + 1
            ld bc, BUF_SIZE - 1
            ld (hl), $40
            ldir
            call ds_tables
            ret c
            call items_init
            ret c
            ld a, OV_SAVE           ; saved games: DS as it starts (and the AYs ready)
            ld hl, OVS_INIT
            call ov_enter
            ld a, 3
            ld (tick60), a
            ld a, (start_machine)   ; a Tandy (2); the checks may make it a PC (0)
            ld (agi_machine), a
            ld a, 3
            ld (agi_display), a     ; EGA
            call text_init
            call agi_reset
            xor a
            call logic_load
            ld a, (agi_error)
            or a
            scf
            ret nz
            ld a, 1
            ld (G_FLAGS + F_SOUND), a
            or a
            ret

; AGI 0FA5h: the start of a game (restart.game too)
agi_reset:
            ld a, (agi_nobjs)
            ld b, a
            ld ix, G_OBJS
            ld c, 0
ar_objs:
            push bc
            push ix
            pop hl
            ld d, h
            ld e, l
            inc de
            ld (hl), 0
            ld bc, OBJ_SIZE - 1
            ldir
            pop bc
            ld (ix + O_NUM), c
            ld de, OBJ_SIZE
            add ix, de
            inc c
            djnz ar_objs
            ld hl, G_VARS           ; the variables and flags (AGI 7463h)
            ld de, G_VARS + 1
            ld bc, 511
            ld (hl), 0
            ldir
            call ctrl_clear
            call logics_forget      ; (AGI 10D0h)
            call res_forget
            call objs_forget
            ld a, (agi_machine)
            ld (G_VARS + V_COMPUTER), a
            ld a, (agi_display)
            ld (G_VARS + V_MONITOR), a
            ld a, 41
            ld (G_VARS + V_INPUT_LEN), a
            ld a, 1
            ld (G_FLAGS + F_NEW_ROOM), a
            ld (player_control), a
            xor a
            ld (picture_num), a
            ld (block_on), a
            ld a, (agi_machine)
            or a
            ld a, 1
            jp z, ar_pc
            ld (G_FLAGS + F_LOGIC0), a
            ld a, 3
ar_pc:
            ld (G_VARS + V_SOUND), a
            ret

; the views, pictures and sounds loaded: none
res_forget:
            ld hl, G_VIEW_IN
            ld de, G_VIEW_IN + 1
            ld bc, 3 * 32 - 1
            ld (hl), 0
            ldir
            ret

ctrl_clear:
            ld hl, G_CTRL
            ld de, G_CTRL + 1
            ld bc, 49
            ld (hl), 0
            ldir
            ret

; AGIDATA.OVL's tables the interpreter uses all the time, into the program
; (lslconv puts AGIDATA.OVL in a page of its own: DS:xxxx at WINDOW + xxxx)
ds_tables:
            ld e, T_FILE
            ld a, F_AGIDATA
            call res_find
            ld a, E_LOGIC
            ld b, $FF
            jp c, agi_fail_c
            ld a, (pb_page)
            ld (ds_page), a
            ld hl, WINDOW + $16A9   ; the arrow keys' directions
            ld de, dir_keys
            ld bc, 9 * 4
            ldir
            ld hl, WINDOW + $16CD   ; the number keys' (a Tandy's)
            ld de, num_keys
            ld bc, 10 * 4
            ldir
            ld hl, WINDOW + $0A59   ; each direction's step in x and y
            ld de, dir_dx
            ld bc, 9 * 2 * 2
            ldir
            ld hl, WINDOW + $0A7D   ; the direction to a place (3x3)
            ld de, dir_to
            ld bc, 9 * 2
            ldir
            ld hl, WINDOW + $08D5   ; loops for directions (2-3 loops, 4 loops)
            ld de, dir_loops
            ld bc, 10 + 9
            ldir
            ld hl, WINDOW + $08F5 + 2   ; each test's arguments
            ld de, test_argc
            ld b, 19
            call ds_argc
            ld hl, WINDOW + $061D + 2   ; each action's
            ld de, cmd_argc
            ld b, CMD_COUNT
            call ds_argc
            ld hl, WINDOW + $17AE   ; the sounds' volume envelope
            ld de, G_ENV
            ld bc, 80
            ldir
            ld a, (WINDOW + $0D0D)  ; the escape character
            ld (text_escape), a
            or a
            ret
; every fourth byte from HL, B of them, to DE
ds_argc:
            ld a, (hl)
            ld (de), a
            inc de
            inc hl
            inc hl
            inc hl
            inc hl
            djnz ds_argc
            ret

agi_fail_c:
            call agi_fail
            scf
            ret

; DE = DS:xxxx of a message of the PC interpreter's own: into msg_buf
ds_message:
            ld a, (ds_page)
            nextreg $57, a
            ld hl, WINDOW
            add hl, de
            ld de, msg_buf
dm_copy:
            ld a, (hl)
            ld (de), a
            inc hl
            inc de
            or a
            jp nz, dm_copy
            ld hl, msg_buf
            ret

; OBJECT (file 1): how many objects, and each inventory item's room (AGI
; reads it at the start; the names stay in RES.BIN, read when needed)
items_init:
            ld e, T_FILE
            ld a, 1
            call res_find
            ld a, E_ITEM
            ld b, $FF
            jp c, agi_fail_c
            ld a, (pb_page)
            ld (obj_page), a
            ld hl, (pb_ptr)
            ld (obj_ptr), hl
            ld hl, (res_len)
            ld (obj_len), hl
            xor a
            ld (avis_i), a
            call obj_byte           ; the names' table's size: 3 bytes an item
            ld l, a
            call obj_byte
            ld h, a
            call obj_byte
            inc a
            cp MAX_OBJS + 1
            jp c, ii_objs
            ld a, MAX_OBJS
ii_objs:
            ld (agi_nobjs), a
            ld c, 3                 ; items = size / 3
            call div16_8
            ld a, h
            or a
            jp z, ii_few
            ld l, 255
ii_few:
            ld a, l
            ld (agi_nitems), a
            or a
            ret z
            ld b, a
            ld hl, G_ITEMS
ii_item:
            call obj_byte
            call obj_byte
            call obj_byte
            ld (hl), a
            inc hl
            djnz ii_item
            or a
            ret

; the next byte of OBJECT, decoded ("Avis Durgan", from its start)
obj_byte:
            push hl
            push bc
            call res_byte
            ld c, a
            ld a, (avis_i)
            ld l, a
            ld h, 0
            ld b, h
            push de
            ld de, avis
            add hl, de
            pop de
            ld a, (hl)
            xor c
            ld c, a
            ld a, (avis_i)
            inc a
            cp 11
            jp c, ob_key
            xor a
ob_key:
            ld (avis_i), a
            ld a, c
            pop bc
            pop hl
            ret

avis:       db "Avis Durgan"

; ------------------------------------------------------------------ the main loop

; one cycle of the game (AGI 015Bh)
agi_cycle:
            xor a
            ld (hk_asked), a
            ; AGI 7EB1h: wait until v10 ticks of 1/20 s have gone by, and
            ; for at least one 60 Hz tick (the PC took longer than that for
            ; a cycle's work anyway)
ac_wait:
            xor a
            call agi_wait
            call agi_stopped
            ret nz
            ld a, (G_VARS + V_DELAY)
            ld b, a
            ld a, (cycle_ticks)
            cp b
            jp c, ac_wait
            xor a
            ld (cycle_ticks), a
            call ctrl_clear         ; AGI 4C23h
            xor a
            ld (G_FLAGS + F_INPUT), a
            ld (G_FLAGS + F_PARSED), a
            call events_process
            call agi_stopped
            ret nz
            ld ix, G_OBJS
            ld a, (player_control)
            or a
            jp nz, ac_player
            ld a, (ix + O_DIR)
            ld (G_VARS + V_EGO_DIR), a
            jp ac_motion
ac_player:
            ld a, (G_VARS + V_EGO_DIR)
            ld (ix + O_DIR), a
ac_motion:
            call objs_motion        ; AGI 0644h
            ld a, (G_VARS + V_SCORE)
            ld (ac_score), a
            ld a, (G_FLAGS + F_SOUND)
            ld (ac_sound), a
ac_logic0:
            xor a
            call logic_call
            jp nc, ac_ran
            call agi_stopped        ; a new room: logic 0 again
            ret nz
            xor a
            ld (G_VARS + V_UNKNOWN), a
            ld (G_VARS + V_OBJ_EDGE), a
            ld (G_VARS + V_OBJ_TOUCH), a
            ld (G_FLAGS + F_INPUT), a
            ld a, (G_VARS + V_SCORE)
            ld (ac_score), a
            jp ac_logic0
ac_ran:
            call agi_stopped
            ret nz
            ld a, (G_VARS + V_EGO_DIR)
            ld (G_OBJS + O_DIR), a
            ld a, (ac_score)
            ld hl, G_VARS + V_SCORE
            cp (hl)
            jp nz, ac_status
            ld a, (ac_sound)
            ld hl, G_FLAGS + F_SOUND
            cp (hl)
            jp z, ac_same
ac_status:
            call text_status_update
ac_same:
            xor a
            ld (G_VARS + V_OBJ_EDGE), a
            ld (G_VARS + V_OBJ_TOUCH), a
            ld (G_FLAGS + F_NEW_ROOM), a
            ld (G_FLAGS + F_RESTART), a
            ld (G_FLAGS + F_RESTORED), a
            ld a, (text_mode)
            or a
            ret nz
            jp objs_animate         ; AGI 0563h

; AGI 357Ch: the events that came in since the last cycle
events_process:
            xor a
            ld (G_VARS + V_KEY), a
            ld (G_VARS + V_UNKNOWN), a
            call menu_if_wanted
ep_next:
            call event_get
            ret z
            ld a, (hl)              ; HL: the event (type, value)
            inc hl
            ld e, (hl)
            inc hl
            ld d, (hl)
            cp EV_KEY
            jp nz, ep_type
            ; AGI 4566h: a key set.key made a controller
            ld hl, G_KEYMAP
            ld b, 39
ep_map:
            ld a, (hl)
            inc hl
            or (hl)
            jp z, ep_unmapped
            dec hl
            ld a, (hl)
            cp e
            jp nz, ep_map_next
            inc hl
            ld a, (hl)
            dec hl
            cp d
            jp nz, ep_map_next
            inc hl                  ; found: a controller
            inc hl
            ld e, (hl)
            ld d, 0
            ld a, EV_CTRL
            jp ep_type
ep_map_next:
            inc hl
            inc hl
            inc hl
            inc hl
            djnz ep_map
ep_unmapped:
            ld a, EV_KEY
            call event_numpad       ; (A: the type again)
ep_type:
            cp EV_KEY
            jp z, ep_key
            cp EV_DIR
            jp z, ep_dir
            cp EV_CTRL
            jp nz, ep_next
            ld a, e                 ; a controller
            cp 50
            jp nc, ep_next
            ld hl, G_CTRL
            ld d, 0
            add hl, de
            ld (hl), 1
            jp ep_next
ep_dir:
            ld a, (G_OBJS + O_DIR)
            cp e
            ld a, e
            jp nz, ep_new_dir
            xor a                   ; the same way again: stop
ep_new_dir:
            ld (G_VARS + V_EGO_DIR), a
            ld a, (player_control)
            or a
            jp z, ep_next
            xor a
            ld (G_OBJS + O_MOTION), a
            jp ep_next
ep_key:
            ld a, e
            ld (G_VARS + V_KEY), a
            ; The remake's own (not in the original): with the quiz cheat
            ; on, X answers an age quiz question right. The quiz is room 6;
            ; v93 holds the right answer (1-4, or 0: any).
            ld a, (quiz_cheat)
            or a
            jp z, ep_no_cheat
            ld a, (G_VARS + V_ROOM)
            cp 6
            jp nz, ep_no_cheat
            ld a, e
            or $20
            cp 'x'
            jp nz, ep_no_cheat
            ld a, (G_VARS + 93)
            dec a
            cp 4
            jp c, ep_answer
            xor a
ep_answer:
            add a, 'a'
            ld (G_VARS + V_KEY), a
ep_no_cheat:
            ld a, (input_on)
            or a
            jp z, ep_next
            call input_line_key     ; DE: the key
            call agi_stopped
            ret nz
            jp ep_next

; AGI 46E8h: on a Tandy the number keys move ego too. A = the event's type,
; DE its value: A, DE as they should be
event_numpad:
            ld b, a
            ld a, (agi_machine)
            cp 2
            ld a, b
            ret nz
            ld hl, num_keys
en_look:
            ld a, (hl)
            inc hl
            or (hl)
            ld a, b
            ret z
            dec hl
            ld a, (hl)
            cp e
            jp nz, en_next
            inc hl
            ld a, (hl)
            dec hl
            cp d
            jp nz, en_next
            inc hl
            inc hl
            ld e, (hl)
            ld d, 0
            ld a, EV_DIR
            ret
en_next:
            inc hl
            inc hl
            inc hl
            inc hl
            jp en_look

; ------------------------------------------------------------------ time

; A = 0 for the cycle's wait, 1 for any other: the machine waits for its
; next 60 Hz tick (and calls agi_tick60)
agi_wait:
            jp host_wait

; a 60 Hz timer tick (AGI 845Ah): the sound, and every third one agi_tick
agi_tick60:
            ld a, (irq_mode)        ; (on the Next the interrupt plays the sound: sys.asm)
            or a
            call z, sound_tick60
            ld hl, tick60
            dec (hl)
            ret nz
            ld (hl), 3
            ; a tick of 1/20 s (AGI 7E35h): the clock and the keyboard
agi_tick:
            ld hl, (agi_ticks)
            inc hl
            ld (agi_ticks), hl
            ld a, h
            or l
            jp nz, at_keys
            ld hl, (agi_ticks + 2)
            inc hl
            ld (agi_ticks + 2), hl
at_keys:
            call keys_to_events     ; AGI 449Ah
            ld a, (clock_paused)
            or a
            ret nz
            ld hl, cycle_ticks
            inc (hl)
            ld hl, clock_frac
            inc (hl)
            ld a, (hl)
            cp 20
            ret c
            ld (hl), 0
            ld hl, G_VARS + V_SECONDS
            inc (hl)
            ld a, (hl)
            cp 60
            ret c
            ld (hl), 0
            inc hl                  ; minutes
            inc (hl)
            ld a, (hl)
            cp 60
            ret c
            ld (hl), 0
            inc hl                  ; hours
            inc (hl)
            ld a, (hl)
            cp 24
            ret c
            ld (hl), 0
            inc hl                  ; days
            inc (hl)
            ret

; AGI 467Fh: the keys waiting, into the event queue; the arrow keys as
; directions (DS:16A9)
keys_to_events:
            call host_key_ready
            ret z
            call host_key_read      ; HL: scan code << 8 | ASCII
#ifndef VIEWER
            ld de, $4600            ; Scroll Lock (AGI 59C1h: the trace window)
            or a
            sbc hl, de
            add hl, de
            jp nz, ke_not_scroll
            ld hl, OVD_TOGGLE
            call ov_debug
            jp keys_to_events
ke_not_scroll:
#endif
            ld a, l
            or a
            jp z, ke_scan
            ld h, 0
ke_scan:
            ld a, h
            or l
            ret z
            ex de, hl
            ld hl, dir_keys
ke_look:
            ld a, (hl)
            inc hl
            or (hl)
            jp z, ke_key
            dec hl
            ld a, (hl)
            cp e
            jp nz, ke_next
            inc hl
            ld a, (hl)
            dec hl
            cp d
            jp nz, ke_next
            inc hl
            inc hl
            ld e, (hl)
            ld d, 0
            ld a, EV_DIR
            call event_push
            jp keys_to_events
ke_next:
            inc hl
            inc hl
            inc hl
            inc hl
            jp ke_look
ke_key:
            ld a, EV_KEY
            call event_push
            jp keys_to_events

; ------------------------------------------------------------------ the events (DS:11B2, 20 of them)

; A = the type, DE = the value: in the queue (AGI 44A9h). Full: lost.
event_push:
            push hl
            push af
            ld a, (ev_head)
            ld b, a
            call ev_addr
            pop af
            ld (hl), a
            inc hl
            ld (hl), e
            inc hl
            ld (hl), d
            ld a, b
            inc a
            cp 20
            jp c, ep_wrap
            xor a
ep_wrap:
            ld hl, ev_tail
            cp (hl)
            jp z, ep_full
            ld (ev_head), a
ep_full:
            pop hl
            ret

; the next event (AGI 44F9h): HL = it (type, value), or Z if there's none
event_get:
            ld a, (ev_tail)
            ld hl, ev_head
            cp (hl)
            ret z
            ld b, a
            inc a
            cp 20
            jp c, eg_wrap
            xor a
eg_wrap:
            ld (ev_tail), a
            ld a, b
            call ev_addr
            or 1                    ; NZ
            ret

; A = an event's place: HL = where it is
ev_addr:
            add a, a
            add a, a
            ld l, a
            ld h, 0
            push de
            ld de, G_EVENTS
            add hl, de
            pop de
            ret

; AGI 459Eh: the next event as a key: HL = the key, 0 for none, FFFFh for
; an event that isn't a key. (Joystick buttons count as Enter and Esc.)
event_key:
            call event_get
            jp nz, ek_have
            ld hl, 0
            ret
ek_have:
            ld a, (hl)
            inc hl
            ld e, (hl)
            inc hl
            ld d, (hl)
            cp EV_KEY
            jp nz, ek_other
            ld a, e                 ; AGI 4634h: the buttons (x01h)
            cp 1
            jp nz, ek_key
            ld a, d
            cp 1
            jp z, ek_enter
            cp 3
            jp z, ek_enter
            cp 2
            jp z, ek_esc
            cp 4
            jp nz, ek_key
ek_esc:
            ld de, $1B
            jp ek_key
ek_enter:
            ld de, $0D
ek_key:
            ex de, hl
            ret
ek_other:
            ld hl, $FFFF
            ret

; ------------------------------------------------------------------ random numbers (AGI 70F9h)

; A = the next random number
agi_random:
            ld hl, (rand_seed)
            ld a, h
            or l
            jp nz, ar_seeded
            call host_bios_ticks    ; the first: the BIOS's time of day
ar_seeded:
            ld de, $7C4D            ; seed = seed * 7C4Dh + 1
            call mul16
            inc hl
            ld (rand_seed), hl
            ld a, l
            xor h
            ret

; HL = HL * DE (the low 16 bits). Keeps DE.
mul16:
            ld b, h
            ld c, l
            ld hl, 0
            ld a, 16
m16_bit:
            add hl, hl
            sla c
            rl b
            jp nc, m16_no
            add hl, de
m16_no:
            dec a
            jp nz, m16_bit
            ret

; HL = HL / C, A = the remainder. Keeps DE.
div16_8:
            xor a
            ld b, 16
d16_bit:
            add hl, hl
            rla
            jp c, d16_sub           ; (C over 80h)
            cp c
            jp c, d16_no
d16_sub:
            sub c
            inc l
d16_no:
            djnz d16_bit
            ret

; ------------------------------------------------------------------ objects

; A = an object's number: IX = it. Out of range: agi_fail, IX = object 0.
obj_ix:
            ld hl, agi_nobjs
            cp (hl)
            jp c, oi_ok
            ld b, a
            ld a, E_OBJECT
            call agi_fail
            xor a
oi_ok:
            ld l, a                 ; * 43 = * 32 + * 8 + * 2 + 1
            ld h, 0
            ld d, h
            ld e, l
            add hl, hl              ; 2
            push hl
            add hl, hl
            add hl, hl              ; 8
            push hl
            add hl, hl
            add hl, hl              ; 32
            add hl, de
            pop de
            add hl, de
            pop de
            add hl, de
            ld de, G_OBJS
            add hl, de
            push hl
            pop ix
            ret

; ------------------------------------------------------------------ the interpreter's own variables

agi_error:  dw 0                    ; the first thing that went wrong, and what about
agi_quit:   db 0
agi_machine: db 0                   ; DS:1126: 0 a PC, 2 a Tandy
start_machine: db 2                 ; (the PC original's -t: a Tandy; test/lockstep.py --machine pc pokes 0)
agi_display: db 0                   ; DS:1128: 3 EGA
agi_nobjs:  db 0
agi_nitems: db 0
agi_ticks:  dw 0, 0                 ; DS:0129: 1/20 s since the start
cycle_ticks: db 0                   ; DS:177A
clock_frac: db 0                    ; DS:177C
clock_paused: db 0                  ; DS:0615
tick60:     db 0                    ; DS:1845: 60 Hz ticks to the next 20 Hz one
rand_seed:  dw 0                    ; DS:1707
player_control: db 0                ; DS:0139
horizon:    db 0                    ; DS:012D
input_on:   db 0                    ; DS:05D3
block_on:   db 0                    ; DS:013D
block_box:  db 0, 0, 0, 0           ; DS:0131: x1, y1, x2, y2
picture_num: db 0                   ; DS:013B
text_mode:  db 0                    ; text.screen is on
quiz_cheat: db 1                    ; the remake's: X answers the age quiz
ev_head:    db 0                    ; DS:1202
ev_tail:    db 0                    ; DS:1204
ac_score:   db 0
ac_sound:   db 0
ds_page:    db 0                    ; AGIDATA.OVL's page
obj_page:   db 0                    ; OBJECT's place in RES.BIN
obj_ptr:    dw 0
obj_len:    dw 0
avis_i:     db 0
dir_keys:   ds 9 * 4                ; DS:16A9: key, direction (words), 0 at the end
num_keys:   ds 10 * 4               ; DS:16CD
dir_dx:     ds 9 * 2                ; DS:0A59: each direction's x step (words)
dir_dy:     ds 9 * 2                ; DS:0A6B: and y
dir_to:     ds 9 * 2                ; DS:0A7D: the direction to a place (words)
dir_loops:  ds 10                   ; DS:08D5: loop for each direction (2-3 loops)
dir_loops4: ds 9                    ; DS:08DF: (4 loops)
