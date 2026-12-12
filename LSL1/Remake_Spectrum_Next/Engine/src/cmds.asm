; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; cmds.asm: the logic actions, the handlers in the table at DS:061D of AGI
; v2.917 (4 bytes each: handler, number of arguments, which are variables).
; Remake_SDL3's cmds.c is the same in C and names each original handler.
;
; cmd_run reads the command's arguments into c_args (how many: from
; AGIDATA.OVL's own table), then jumps to its handler. A handler returns
; carry to stop the logic (new.room, call.v that changed room, quit...).

CMD_COUNT   EQU 174

; A = an action, its arguments next at HL. Carry: stop running logics.
cmd_run:
            cp CMD_COUNT
            jp nc, cmd_unknown
            ld (c_op), a
            ld e, a
            ld d, 0
            push hl
            ld hl, cmd_argc
            add hl, de
            ld b, (hl)
            pop hl
            ld de, c_args
            inc b
            dec b
            jp z, cr_got
cr_arg:
            call lg_fetch
            ld (de), a
            inc de
            djnz cr_arg
cr_got:
            ld (lg_pc), hl
            call cmd_trace
            ld a, (c_op)
            ld l, a
            ld h, 0
            add hl, hl
            ld de, cmd_table
            add hl, de
            ld e, (hl)
            inc hl
            ld d, (hl)
            ex de, hl
            jp (hl)

; (the checks stop here to see each command)
cmd_trace:
#ifndef VIEWER
            ld a, (trace_state)     ; AGI 02DAh: the trace window's line
            dec a
            ret nz
            ld hl, OVD_ACTION
            call ov_debug
            jp tr_back              ; (the logic mapped again, IY its record)
#else
            ret
#endif

cmd_unknown:
            ld (c_op), a
c_todo:                             ; a command that isn't done yet
            ld a, (c_op)
            ld b, a
            ld a, E_COMMAND
            call agi_fail
            scf
            ret

cmd_table:
            dw c_todo, c_inc, c_dec, c_assignn, c_assignv, c_addn, c_addv, c_subn          ; 00
            dw c_subv, c_lindv, c_rind, c_lindn, c_set, c_reset, c_toggle, c_setv          ; 08
            dw c_resetv, c_togglev, c_newroom, c_newroomv, c_loadlogic, c_loadlogicv, c_call, c_callv ; 10
            dw c_loadpic, c_drawpic, c_showpic, c_discardpic, c_overlaypic, c_showpri, c_loadview, c_loadviewv ; 18
            dw c_discardview, c_animate, c_unanimate, c_draw, c_erase, c_position, c_positionv, c_getposn ; 20
            dw c_reposition, c_setview, c_setviewv, c_setloop, c_setloopv, c_fixloop, c_releaseloop, c_setcel ; 28
            dw c_setcelv, c_lastcel, c_curcel, c_curloop, c_curview, c_numloops, c_setpri, c_setpriv ; 30
            dw c_releasepri, c_getpri, c_stopupdate, c_startupdate, c_forceupdate, c_ignhor, c_obshor, c_sethorizon ; 38
            dw c_water, c_land, c_anything, c_ignobjs, c_obsobjs, c_distance, c_stopcyc, c_startcyc ; 40
            dw c_normalcyc, c_endofloop, c_revcyc, c_revloop, c_cycletime, c_stopmotion, c_startmotion, c_stepsize ; 48
            dw c_steptime, c_moveobj, c_moveobjv, c_followego, c_wander, c_normalmotion, c_setdir, c_getdir ; 50
            dw c_ignblocks, c_obsblocks, c_block, c_unblock, c_get, c_getv, c_drop, c_put ; 58
            dw c_putv, c_getroomv, c_loadsound, c_sound, c_stopsound, c_print, c_printv, c_display ; 60
            dw c_displayv, c_clearlines, c_textscreen, c_graphics, c_cursorchar, c_textattr, c_shake, c_configure ; 68
            dw c_statuson, c_statusoff, c_setstring, c_getstring, c_wordtostring, c_parse, c_getnum, c_preventinput ; 70
            dw c_acceptinput, c_setkey, c_addtopic, c_addtopicv, c_status, c_savegame, c_restoregame, c_nothing1 ; 78
            dw c_restart, c_showobj, c_random, c_progcontrol, c_playercontrol, c_objstatusv, c_quit, c_showmem ; 80
            dw c_pause, c_echoline, c_cancelline, c_nothing, c_nothing, c_version, c_scriptsize, c_setgameid ; 88
            dw c_nothing1, c_setscan, c_resetscan, c_repositionto, c_repositiontov, c_traceon, c_traceinfo, c_printat ; 90
            dw c_printatv, c_discardviewv, c_cleartextrect, c_nothing, c_setmenu, c_setmenuitem, c_submitmenu, c_enableitem ; 98
            dw c_disableitem, c_menuinput, c_showobjv, c_todo, c_todo, c_muln, c_mulv, c_divn ; A0
            dw c_divv, c_closewindow, c_todo, c_pushscript, c_popscript, c_todo ; A8

; ------------------------------------------------------------------ helpers

; A = a variable's number: A = its value. Keeps everything else but HL.
var_of:
            ld l, a
            ld h, G_VARS >> 8
            ld a, (hl)
            ret

; HL = v[c_args]
v0_addr:
            ld a, (c_args)
            ld l, a
            ld h, G_VARS >> 8
            ret

; c_args + 1..: the variables' values instead (B of them)
args_v:
            ld de, c_args
av_next:
            ld a, (de)
            ld l, a
            ld h, G_VARS >> 8
            ld a, (hl)
            ld (de), a
            inc de
            djnz av_next
            ret

; IX = object c_args[0]
obj_arg:
            ld a, (c_args)
            jp obj_ix

c_nothing1:
c_nothing:
            or a
            ret

; ------------------------------------------------------------------ variables

c_inc:                              ; AGI 728Eh
            call v0_addr
            ld a, (hl)
            inc a
            jp z, ci_max
            ld (hl), a
ci_max:
            or a
            ret
c_dec:                              ; AGI 72A1h
            call v0_addr
            ld a, (hl)
            or a
            ret z
            dec (hl)
            or a
            ret
c_assignv:
            ld b, 1
            call v1_value
c_assignn:
            call v0_addr
            ld a, (c_args + 1)
            ld (hl), a
            or a
            ret
c_addv:
            call v1_value
c_addn:
            call v0_addr
            ld a, (c_args + 1)
            add a, (hl)
            ld (hl), a
            or a
            ret
c_subv:
            call v1_value
c_subn:
            call v0_addr
            ld a, (c_args + 1)
            ld b, a
            ld a, (hl)
            sub b
            ld (hl), a
            or a
            ret
; c_args[1] = v[c_args[1]]
v1_value:
            ld a, (c_args + 1)
            call var_of
            ld (c_args + 1), a
            ret
c_lindv:                            ; v[v[a0]] = v[a1]
            call v1_value
c_lindn:                            ; v[v[a0]] = a1
            call v0_addr
            ld l, (hl)
            ld a, (c_args + 1)
            ld (hl), a
            or a
            ret
c_rind:                             ; v[a0] = v[v[a1]]
            call v1_value
            call v1_value
            jp c_assignn
c_muln:
            call v0_addr
            ld a, (c_args + 1)
            ld e, a
            ld d, 0
            ld l, (hl)
            ld h, d
            call mul16
            ld a, l
            push af
            call v0_addr
            pop af
            ld (hl), a
            or a
            ret
c_mulv:
            call v1_value
            jp c_muln
c_divv:
            call v1_value
c_divn:
            ld a, (c_args + 1)
            or a
            jp nz, cd_ok
            ld b, a
            ld a, E_DIV
            call agi_fail
            scf
            ret
cd_ok:
            ld c, a
            call v0_addr
            ld l, (hl)
            ld h, 0
            call div16_8
            ld a, l
            push af
            call v0_addr
            pop af
            ld (hl), a
            or a
            ret
c_random:                           ; AGI 4F42h: v[a2] = a0 + random % (a1 - a0 + 1)
            call agi_random
            ld l, a
            ld h, 0
            ld a, (c_args)
            ld b, a
            ld a, (c_args + 1)
            sub b
            inc a                   ; (0: a range of 256)
            jp z, cr_256
            ld c, a
            call div16_8
            jp cr_add
cr_256:
            ld a, l
cr_add:
            ld b, a
            ld a, (c_args)
            add a, b
            ld b, a
            ld a, (c_args + 2)
            ld l, a
            ld h, G_VARS >> 8
            ld (hl), b
            or a
            ret

; ------------------------------------------------------------------ flags

; HL = f[c_args[0]]
f0_addr:
            ld a, (c_args)
            ld l, a
            ld h, G_FLAGS >> 8
            ret
; HL = f[v[c_args[0]]]
f0v_addr:
            call v0_addr
            ld l, (hl)
            ld h, G_FLAGS >> 8
            ret
c_set:
            call f0_addr
            ld (hl), 1
            or a
            ret
c_reset:
            call f0_addr
            ld (hl), 0
            or a
            ret
c_toggle:
            call f0_addr
cf_toggle:
            ld a, (hl)
            xor 1
            ld (hl), a
            or a
            ret
c_setv:
            call f0v_addr
            ld (hl), 1
            or a
            ret
c_resetv:
            call f0v_addr
            ld (hl), 0
            or a
            ret
c_togglev:
            call f0v_addr
            jp cf_toggle

; A = a flag: set / reset
flag_set:
            ld l, a
            ld h, G_FLAGS >> 8
            ld (hl), 1
            ret
flag_reset:
            ld l, a
            ld h, G_FLAGS >> 8
            ld (hl), 0
            ret

; ------------------------------------------------------------------ logics and rooms

c_newroomv:
            ld b, 1
            call args_v
c_newroom:                          ; AGI 1792h
            ld a, (c_args)
            call new_room
            scf
            ret
c_loadlogicv:
            ld b, 1
            call args_v
c_loadlogic:
            ld a, (c_args)
            call logic_load
            or a
            ret
c_callv:
            ld b, 1
            call args_v
c_call:                             ; AGI 125Ah
            ld a, (c_args)
            jp logic_call
c_setscan:                          ; AGI 1335h: running starts here next time
            ld a, (lg_cur)
            call lg_find
            ld a, (lg_page)
            ld hl, (lg_pc)
            call lg_tell
            ld (iy + LG_SCAN), e
            ld (iy + LG_SCAN + 1), d
            or a
            ret
c_resetscan:                        ; AGI 134Ah
            ld a, (lg_cur)
            call lg_find
            ld (iy + LG_SCAN), 2
            ld (iy + LG_SCAN + 1), 0
            or a
            ret

; A = the new room (AGI 1792h)
new_room:
            ld (nr_room), a
            call sound_stop         ; AGI 516Ch
            call objs_forget        ; AGI 1485h
            call keys_flush         ; AGI 4482h
            call script_reset       ; AGI 6FB5h
            ld a, (agi_nobjs)
            ld b, a
            ld ix, G_OBJS
nr_obj:
            ld a, (ix + O_FLAGS)
            and 255 - (OF_ANIMATED | OF_DRAWN)
            or OF_UPDATE
            ld (ix + O_FLAGS), a
            xor a
            ld (ix + O_CEL_OFS), a
            ld (ix + O_CEL_OFS + 1), a
            ld (ix + O_VIEW_OFS), a
            ld (ix + O_VIEW_OFS + 1), a
            ld (ix + O_BLIT), a
            ld (ix + O_BLIT + 1), a
            inc a
            ld (ix + O_STEP_TIME), a
            ld (ix + O_STEP_CNT), a
            ld (ix + O_CYC_CNT), a
            ld (ix + O_CYC_TIME), a
            ld (ix + O_STEP_SIZE), a
            ld de, OBJ_SIZE
            add ix, de
            djnz nr_obj
            call logics_forget      ; AGI 10D0h
            call res_forget
            ld a, 1
            ld (player_control), a
            xor a
            ld (block_on), a
            ld a, 36
            ld (horizon), a
            ld a, (G_VARS + V_ROOM)
            ld (G_VARS + V_PREV_ROOM), a
            ld a, (nr_room)
            ld (G_VARS + V_ROOM), a
            xor a
            ld (G_VARS + V_OBJ_EDGE), a
            ld (G_VARS + V_OBJ_TOUCH), a
            ld a, (G_OBJS + O_VIEW)
            ld (G_VARS + V_EGO_VIEW), a
            ld a, (nr_room)
            call logic_load
            ld a, (trace_logic)     ; AGI 182Bh
            or a
            call nz, logic_load_unrecorded
            ld ix, G_OBJS
            ld a, (G_VARS + V_EGO_EDGE)
            cp 1
            jp nz, nr_e2
            ld (ix + O_Y), PIC_H - 1
            ld (ix + O_Y + 1), 0
            jp nr_edged
nr_e2:
            cp 2
            jp nz, nr_e3
            ld (ix + O_X), 0
            ld (ix + O_X + 1), 0
            jp nr_edged
nr_e3:
            cp 3
            jp nz, nr_e4
            ld (ix + O_Y), 37
            ld (ix + O_Y + 1), 0
            jp nr_edged
nr_e4:
            cp 4
            jp nz, nr_edged
            ld l, (ix + O_XSIZE)
            ld h, (ix + O_XSIZE + 1)
            ex de, hl
            ld hl, PIC_W
            or a
            sbc hl, de
            ld (ix + O_X), l
            ld (ix + O_X + 1), h
nr_edged:
            xor a
            ld (G_VARS + V_EGO_EDGE), a
            ld a, 1
            ld (G_FLAGS + F_NEW_ROOM), a
            call ctrl_clear         ; AGI 4C23h
            call text_status_update
            jp text_input_redraw

nr_room:    db 0
trace_logic: db 0                   ; DS:1D08: trace.info's logic, loaded with each room
trace_top:  db 0
trace_height: db 0
#ifndef VIEWER
trace_state: db 0                   ; DS:1D06: the trace window 0 off, 1 on, 2 on
                                    ; but quiet until the next logic call (+)
trace_sep:  db 0                    ; DS:1D16: logic 0 called: a line of = first
trace_op:   db 0                    ; the test being traced, and where its
trace_pc:   dw 0                    ; arguments were (said's are read again)
trace_page: db 0

c_traceon:                          ; AGI 8BCAh
            ld hl, OVD_ON
; HL = a routine of ov_debug.asm: run it
ov_debug:
            ld a, OV_DEBUG
            jp ov_enter
#else
c_traceon   EQU c_nothing
#endif

c_traceinfo:                        ; AGI 8C76h
            ld a, (c_args)
            ld (trace_logic), a
            ld a, (c_args + 1)
            ld (trace_top), a
            ld a, (c_args + 2)
            cp 2
            jp nc, cti_h
            ld a, 2
cti_h:
            ld (trace_height), a
            or a
            ret

; ------------------------------------------------------------------ pictures (AGI 4A3Bh load, 4ACFh draw, 4B3Bh overlay)

; A = a number, HL = a table of bits (G_VIEW_IN, G_PIC_IN, G_SND_IN):
; HL = its byte, B = its bit, A = (HL) and B (NZ if it's set)
bit_of:
            ld c, a
            rrca
            rrca
            rrca
            and $1F
            add a, l
            ld l, a
            ld a, 0
            adc a, h
            ld h, a
            ld a, c
            and 7
            ld b, 1
            jp z, bo_got
bo_shift:
            sla b
            dec a
            jp nz, bo_shift
bo_got:
            ld a, (hl)
            and b
            ret

c_loadpic:
            ld b, 1
            call args_v
            ld a, (c_args)
pic_load:
            ld (cp_num), a
            ld hl, G_PIC_IN
            call bit_of
            ret nz
            ld a, (cp_num)          ; AGI 4A58h
            ld c, a
            ld a, 2
            call script_add
            ld a, (cp_num)
            ld e, T_PICTURE
            call res_find
            jp c, cp_missing
            call objs_erase_all
            ld a, (cp_num)
            ld hl, G_PIC_IN
            call bit_of
            ld a, b
            or (hl)
            ld (hl), a
            call objs_draw_all
            or a
            ret
cp_missing:
            ld a, (cp_num)
            ld b, a
            ld a, E_PICTURE
            call agi_fail
            scf
            ret

c_drawpic:
            ld b, 1
            call args_v
            ld a, (c_args)
            ld (picture_num), a
            xor a
            jp pic_show
c_overlaypic:
            ld b, 1
            call args_v
            ld a, 1
; c_args[0] = the picture, A = 1 to draw it over what's there
pic_show:
            ld (cp_over), a
            ld a, (c_args)
            ld (cp_num), a
            ld hl, G_PIC_IN
            call bit_of
            jp z, cp_missing        ; (error 12h: not loaded)
            ld a, (cp_over)         ; AGI 4AF8h, 4B60h
            or a
            ld a, 4
            jp z, cp_s
            ld a, 8
cp_s:
            push af
            ld a, (cp_num)
            ld c, a
            pop af
            call script_add
            call objs_erase_all
            ld a, (cp_over)
            or a
            ld a, (cp_num)
            jp nz, cp_overlay
            call pic_draw           ; (clears to white, priority 4: AGI 637Eh)
            jp cp_drawn
cp_overlay:
            call pic_overlay
cp_drawn:
            call objs_draw_all
            ld a, (cp_over)
            or a
            call nz, objs_note_moves_all
            xor a
            ld (pic_shown), a
            or a
            ret

c_showpic:                          ; AGI 4B82h
            xor a
            ld (G_FLAGS + F_NO_CLOSE), a
            call text_close_window
            call text_picture_shown
            ld a, 1
            ld (pic_shown), a
            call show_picture
            or a
            ret

c_discardpic:                       ; AGI 4BAAh
            ld b, 1
            call args_v
            ld a, (c_args)
            ld (cp_num), a
            ld hl, G_PIC_IN
            call bit_of
            jp z, cp_missing
            ld a, (cp_num)          ; AGI 4BF3h
            ld c, a
            ld a, 6
            call script_add
            call objs_erase_all
            ld a, (cp_num)
            ld hl, G_PIC_IN
            call bit_of
            ld a, b
            cpl
            and (hl)
            ld (hl), a
            call objs_draw_all
            or a
            ret

cp_num:     db 0
cp_over:    db 0
pic_shown:  db 0                    ; DS:120E: the picture is on the screen

; ------------------------------------------------------------------ views

c_loadviewv:
            ld b, 1
            call args_v
c_loadview:
            ld a, (c_args)
            call view_load
            or a
            ret
c_discardviewv:
            ld b, 1
            call args_v
c_discardview:
            ld a, (c_args)
            call view_discard
            or a
            ret

; ------------------------------------------------------------------ objects

c_animate:
            ld a, (c_args)
            call obj_animate
            or a
            ret
c_unanimate:
            call objs_unanimate_all
            or a
            ret
c_draw:                             ; AGI 0A06h
            call obj_arg
            call obj_draw
            or a
            ret
c_erase:
            call obj_arg
            call obj_erase
            or a
            ret
c_positionv:
            call v12_values
c_position:
            call obj_arg
            ld a, (c_args + 1)
            ld (ix + O_X), a
            ld (ix + O_PREV_X), a
            ld a, (c_args + 2)
            ld (ix + O_Y), a
            ld (ix + O_PREV_Y), a
            xor a
            ld (ix + O_X + 1), a
            ld (ix + O_PREV_X + 1), a
            ld (ix + O_Y + 1), a
            ld (ix + O_PREV_Y + 1), a
            ret
; c_args[1], [2] = the variables' values
v12_values:
            call v1_value
            ld a, (c_args + 2)
            call var_of
            ld (c_args + 2), a
            ret
c_getposn:
            call obj_arg
            ld a, (c_args + 1)
            ld l, a
            ld h, G_VARS >> 8
            ld a, (ix + O_X)
            ld (hl), a
            ld a, (c_args + 2)
            ld l, a
            ld a, (ix + O_Y)
            ld (hl), a
            or a
            ret
c_reposition:                       ; AGI 7C20h
            call obj_arg
            set 2, (ix + O_FLAGS + 1)   ; OH_REPOS
            call v12_values
            ld a, (c_args + 1)
            ld de, O_X
            call repos_axis
            ld a, (c_args + 2)
            ld de, O_Y
            call repos_axis
            call obj_fix_position
            or a
            ret
; the object's word at IX + DE moves on A (signed); not below 0
repos_axis:
            push ix
            pop hl
            add hl, de
            ld e, (hl)
            inc hl
            ld d, (hl)
            ld c, a
            or a
            jp p, ra_add
            neg                     ; -d
            ld b, a
            ld a, d                 ; v < -d: 0
            or a
            jp nz, ra_add
            ld a, e
            cp b
            jp nc, ra_add
            ld (hl), 0
            dec hl
            ld (hl), 0
            ret
ra_add:
            push hl                 ; v + d (signed)
            ex de, hl
            ld a, c
            ld e, a
            rla
            sbc a, a
            ld d, a
            add hl, de
            ex de, hl
            pop hl
            ld (hl), d
            dec hl
            ld (hl), e
            ret
c_repositiontov:
            call v12_values
c_repositionto:                     ; AGI 7CB0h
            call obj_arg
            ld a, (c_args + 1)
            ld (ix + O_X), a
            ld (ix + O_X + 1), 0
            ld a, (c_args + 2)
            ld (ix + O_Y), a
            ld (ix + O_Y + 1), 0
            set 2, (ix + O_FLAGS + 1)
            call obj_fix_position
            or a
            ret
c_setviewv:
            call v1_value
c_setview:
            call obj_arg
            ld a, (c_args + 1)
            call obj_set_view
            or a
            ret
c_setloopv:
            call v1_value
c_setloop:
            call obj_arg
            ld a, (c_args + 1)
            call obj_set_loop
            or a
            ret
c_fixloop:
            call obj_arg
            set 5, (ix + O_FLAGS + 1)   ; OH_FIX_LOOP
            or a
            ret
c_releaseloop:
            call obj_arg
            res 5, (ix + O_FLAGS + 1)
            or a
            ret
c_setcelv:
            call v1_value
c_setcel:
            call obj_arg
            ld a, (c_args + 1)
            call obj_set_cel
            res 4, (ix + O_FLAGS + 1)   ; OH_NO_ADV
            or a
            ret
; v[a1] = the object's byte at offset A
obj_to_var:
            ld e, a
            ld d, 0
            push de
            call obj_arg
            pop de
            push ix
            pop hl
            add hl, de
            ld b, (hl)
            ld a, (c_args + 1)
            ld l, a
            ld h, G_VARS >> 8
            ld (hl), b
            or a
            ret
c_lastcel:
            ld a, O_CELS
            call obj_to_var
            dec (hl)
            or a
            ret
c_curcel:
            ld a, O_CEL
            jp obj_to_var
c_curloop:
            ld a, O_LOOP
            jp obj_to_var
c_curview:
            ld a, O_VIEW
            jp obj_to_var
c_numloops:
            ld a, O_LOOPS
            jp obj_to_var
c_getpri:
            ld a, O_PRIORITY
            jp obj_to_var
c_getdir:
            ld a, O_DIR
            jp obj_to_var
c_setpriv:
            call v1_value
c_setpri:
            call obj_arg
            set 2, (ix + O_FLAGS)   ; OF_FIX_PRI
            ld a, (c_args + 1)
            ld (ix + O_PRIORITY), a
            or a
            ret
c_releasepri:
            call obj_arg
            res 2, (ix + O_FLAGS)
            or a
            ret
c_stopupdate:
            call obj_arg
            call obj_stop_update
            or a
            ret
c_startupdate:
            call obj_arg
            call obj_start_update
            or a
            ret
c_forceupdate:                      ; AGI 6A51h
            call obj_arg
            call objs_erase_all
            call objs_draw_all
            call objs_note_moves_all
            or a
            ret
c_ignhor:
            call obj_arg
            set 3, (ix + O_FLAGS)
            or a
            ret
c_obshor:
            call obj_arg
            res 3, (ix + O_FLAGS)
            or a
            ret
c_sethorizon:
            ld a, (c_args)
            ld (horizon), a
            or a
            ret
c_water:
            call obj_arg
            set 0, (ix + O_FLAGS + 1)
            or a
            ret
c_land:
            call obj_arg
            set 3, (ix + O_FLAGS + 1)
            or a
            ret
c_anything:
            call obj_arg
            ld a, (ix + O_FLAGS + 1)
            and 255 - (OH_WATER | OH_LAND)
            ld (ix + O_FLAGS + 1), a
            or a
            ret
c_ignobjs:
            call obj_arg
            set 1, (ix + O_FLAGS + 1)
            or a
            ret
c_obsobjs:
            call obj_arg
            res 1, (ix + O_FLAGS + 1)
            or a
            ret
c_ignblocks:
            call obj_arg
            set 1, (ix + O_FLAGS)
            or a
            ret
c_obsblocks:
            call obj_arg
            res 1, (ix + O_FLAGS)
            or a
            ret
c_distance:                         ; AGI 47EFh
            ld a, (c_args + 1)
            call obj_ix
            push ix
            call obj_arg
            pop iy
            ld a, (ix + O_FLAGS)
            and (iy + O_FLAGS)
            and OF_DRAWN
            ld b, $FF
            jp z, cdi_put
            ld l, (ix + O_Y)        ; |a.y - b.y|
            ld h, (ix + O_Y + 1)
            ld e, (iy + O_Y)
            ld d, (iy + O_Y + 1)
            or a
            sbc hl, de
            call abs_hl
            push hl
            push iy
            call obj_mid_x          ; a.x + a.xsize / 2
            ex de, hl
            pop ix
            push de
            call obj_mid_x
            pop de
            or a
            sbc hl, de
            call abs_hl
            pop de
            add hl, de
            ld a, h
            or a
            ld b, $FE
            jp nz, cdi_put
            ld a, l
            cp $FF
            jp nc, cdi_put
            ld b, l
cdi_put:
            ld a, (c_args + 2)
            ld l, a
            ld h, G_VARS >> 8
            ld (hl), b
            or a
            ret
; HL = |HL|
abs_hl:
            bit 7, h
            ret z
            xor a
            sub l
            ld l, a
            sbc a, a
            sub h
            ld h, a
            ret
; HL = IX's x + its width / 2
obj_mid_x:
            ld l, (ix + O_XSIZE)
            ld h, (ix + O_XSIZE + 1)
            sra h
            rr l
            ld e, (ix + O_X)
            ld d, (ix + O_X + 1)
            add hl, de
            ret
c_stopcyc:
            call obj_arg
            res 5, (ix + O_FLAGS)
            or a
            ret
c_startcyc:
            call obj_arg
            set 5, (ix + O_FLAGS)
            or a
            ret
c_normalcyc:
            xor a
            jp cyc_set
c_revcyc:
            ld a, 3
cyc_set:
            push af
            call obj_arg
            pop af
            ld (ix + O_CYCLE), a
            set 5, (ix + O_FLAGS)
            or a
            ret
c_endofloop:
            ld a, 1
            jp cyc_flag
c_revloop:
            ld a, 2
cyc_flag:
            push af
            call obj_arg
            pop af
            ld (ix + O_CYCLE), a
            ld a, (ix + O_FLAGS)
            or OF_CYCLING | OF_UPDATE
            ld (ix + O_FLAGS), a
            set 4, (ix + O_FLAGS + 1)   ; OH_NO_ADV
            ld a, (c_args + 1)
            ld (ix + O_PARM), a
            call flag_reset
            or a
            ret
c_cycletime:
            call v1_value
            call obj_arg
            ld a, (c_args + 1)
            ld (ix + O_CYC_TIME), a
            ld (ix + O_CYC_CNT), a
            or a
            ret
c_stopmotion:                       ; AGI 6E01h
            call obj_arg
            xor a
            ld (ix + O_DIR), a
            ld (ix + O_MOTION), a
            ld a, (c_args)
            or a
            ret nz
            ld (G_VARS + V_EGO_DIR), a
            ld (player_control), a
            ret
c_startmotion:                      ; AGI 6E3Eh
            call obj_arg
            xor a
            ld (ix + O_MOTION), a
            ld a, (c_args)
            or a
            ret nz
            ld (G_VARS + V_EGO_DIR), a
            inc a
            ld (player_control), a
            or a
            ret
c_stepsize:
            call v1_value
            call obj_arg
            ld a, (c_args + 1)
            ld (ix + O_STEP_SIZE), a
            or a
            ret
c_steptime:
            call v1_value
            call obj_arg
            ld a, (c_args + 1)
            ld (ix + O_STEP_CNT), a
            ld (ix + O_STEP_TIME), a
            or a
            ret
c_moveobjv:
            call v12_values
            ld a, (c_args + 3)
            call var_of
            ld (c_args + 3), a
c_moveobj:                          ; AGI 6C1Dh
            call obj_arg
            ld (ix + O_MOTION), 3
            ld a, (c_args + 1)
            ld (ix + O_PARM), a
            ld a, (c_args + 2)
            ld (ix + O_PARM + 1), a
            ld a, (ix + O_STEP_SIZE)
            ld (ix + O_PARM + 2), a
            ld a, (c_args + 3)
            or a
            jp z, cmo_step
            ld (ix + O_STEP_SIZE), a
cmo_step:
            ld a, (c_args + 4)
            ld (ix + O_PARM + 3), a
            call flag_reset
            set 4, (ix + O_FLAGS)
            ld a, (c_args)
            or a
            jp nz, cmo_go
            ld (player_control), a
cmo_go:
            call obj_motion_move
            or a
            ret
c_followego:                        ; AGI 6D3Bh
            call obj_arg
            ld (ix + O_MOTION), 2
            ld a, (c_args + 1)
            cp (ix + O_STEP_SIZE)
            jp nc, cfe_step
            ld a, (ix + O_STEP_SIZE)
cfe_step:
            ld (ix + O_PARM), a
            ld a, (c_args + 2)
            ld (ix + O_PARM + 1), a
            call flag_reset
            ld (ix + O_PARM + 2), $FF
            set 4, (ix + O_FLAGS)
            or a
            ret
c_wander:                           ; AGI 6DA1h
            call obj_arg
            ld a, (c_args)
            or a
            jp nz, cw_go
            ld (player_control), a
cw_go:
            ld (ix + O_MOTION), 1
            set 4, (ix + O_FLAGS)
            or a
            ret
c_normalmotion:
            call obj_arg
            ld (ix + O_MOTION), 0
            or a
            ret
c_setdir:
            call v1_value
            call obj_arg
            ld a, (c_args + 1)
            ld (ix + O_DIR), a
            or a
            ret
c_block:
            ld hl, c_args
            ld de, block_box
            ld bc, 4
            ldir
            ld a, 1
            ld (block_on), a
            or a
            ret
c_unblock:
            xor a
            ld (block_on), a
            ret
c_progcontrol:                      ; AGI 6F68h
            xor a
            ld (player_control), a
            ret
c_playercontrol:                    ; AGI 6F7Ah
            ld a, 1
            ld (player_control), a
            xor a
            ld (G_OBJS + O_MOTION), a
            ret

; add.to.pic (AGI 2D52h): view, loop, cel, x, y, priority, margin
c_addtopicv:
            ld b, 7
            call args_v
c_addtopic:
            ld a, (c_args + 6)      ; the priority byte: margin << 4 | priority
            add a, a
            add a, a
            add a, a
            add a, a
            ld b, a
            ld a, (c_args + 5)
            or b
            ld (c_args + 5), a
            call add_to_pic
            or a
            ret

; ------------------------------------------------------------------ inventory items

; A = an item: HL = its room (out of range: agi_fail, and HL = item 0's)
item_ptr:
            ld hl, agi_nitems
            cp (hl)
            jp c, ip_ok
            ld b, a
            ld a, E_ITEM
            call agi_fail
            xor a
ip_ok:
            ld l, a
            ld h, 0
            ld de, G_ITEMS
            add hl, de
            ret
c_get:
            ld a, (c_args)
            ld b, $FF
item_put:
            push bc
            call item_ptr
            pop bc
            ld (hl), b
            or a
            ret
c_getv:
            ld a, (c_args)
            call var_of
            ld b, $FF
            jp item_put
c_drop:
            ld a, (c_args)
            ld b, 0
            jp item_put
c_put:
            ld a, (c_args + 1)
            call var_of
            ld b, a
            ld a, (c_args)
            jp item_put
c_putv:
            ld a, (c_args + 1)
            call var_of
            ld b, a
            ld a, (c_args)
            call var_of
            jp item_put
c_getroomv:
            ld a, (c_args)
            call var_of
            call item_ptr
            ld b, (hl)
            ld a, (c_args + 1)
            ld l, a
            ld h, G_VARS >> 8
            ld (hl), b
            or a
            ret


; ------------------------------------------------------------------ sounds

c_loadsound:
            ld a, (c_args)
            call sound_load
            or a
            ret
c_sound:
            ld a, (c_args + 1)
            ld c, a
            ld a, (c_args)
            call sound_start
            or a
            ret
c_stopsound:
            call sound_stop
            or a
            ret

; ------------------------------------------------------------------ text

c_printv:
            ld b, 1
            call args_v
c_print:
            ld a, (c_args)
            call msg_get
            ld bc, $FFFF
            ld a, $FF
            call text_print
            or a
            ret
c_printatv:
            ld b, 4
            call args_v
c_printat:
            ld a, (c_args)
            call msg_get
            ld a, (c_args + 1)
            ld b, a
            ld a, (c_args + 2)
            ld c, a
            ld a, (c_args + 3)
            or a
            jp nz, cpa_w
            ld a, 30
cpa_w:
            call text_print
            or a
            ret
c_displayv:
            ld b, 3
            call args_v
c_display:
            ld a, (c_args + 2)
            call msg_get
            ld a, (c_args)
            ld b, a
            ld a, (c_args + 1)
            ld c, a
            call text_display
            or a
            ret
c_clearlines:
            ld a, (c_args)
            ld b, a
            ld a, (c_args + 1)
            ld c, a
            ld a, (c_args + 2)
            call text_clear_lines
            or a
            ret
c_cleartextrect:
            call text_clear_rect    ; (c_args: r1, c1, r2, c2, attr)
            or a
            ret
c_textscreen:
            ld a, 1
            call text_set_mode
            or a
            ret
c_graphics:
            xor a
            call text_set_mode
            or a
            ret
c_cursorchar:
            ld a, (c_args)
            call msg_get
            ld a, (hl)
            ld (cursor_char), a
            or a
            ret
c_textattr:
            ld a, (c_args)
            ld b, a
            ld a, (c_args + 1)
            call text_set_attr
            or a
            ret
c_shake:
            or a                    ; (the screen shakes: later)
            ret
c_configure:
            ld a, (c_args)
            ld (pic_row), a
            ld a, (c_args + 1)
            ld (input_row), a
            ld a, (c_args + 2)
            ld (status_row), a
            ld a, (pic_row)         ; DS:05DF
            add a, 21
            ld (pic_end), a
            or a
            ret
c_statuson:
            ld a, 1
            ld (status_on), a
            call text_status_update
            or a
            ret
c_statusoff:
            xor a
            ld (status_on), a
            ld a, (status_row)
            ld b, a
            ld c, a
            xor a
            call text_clear_lines
            or a
            ret
c_setstring:                        ; AGI 4D21h
            ld a, (c_args + 1)
            call msg_get
            push hl
            ld a, (c_args)
            call string_addr
            ex de, hl
            pop hl
            ld b, 39
css_copy:
            ld a, (hl)
            ld (de), a
            or a
            ret z
            inc hl
            inc de
            djnz css_copy
            xor a
            ld (de), a
            ret
c_wordtostring:                     ; AGI 0D70h: a word of the line typed
            ld a, (c_args + 1)
            call word_text
            push hl
            ld a, (c_args)
            call string_addr
            ex de, hl
            pop hl
            ld b, 39
            jp css_copy
c_parse:                            ; AGI 1958h: reset f2 and f4 first (so said()
            xor a                   ; works again on a second parse in the same
            ld (G_FLAGS + F_INPUT), a   ; cycle), then parse s0-s11 only
            ld (G_FLAGS + F_PARSED), a
            ld a, (c_args)
            cp 12
            jr nc, cp_none
            call string_addr
            call parse_line
cp_none:
            or a
            ret
c_getnum:                           ; AGI 7126h
            ld a, (c_args)
            call msg_get
            call text_get_num       ; A = the number typed
            ld b, a
            ld a, (c_args + 1)
            ld l, a
            ld h, G_VARS >> 8
            ld (hl), b
            or a
            ret
c_preventinput:
            xor a
            ld (input_on), a
            call text_input_enable
            or a
            ret
c_acceptinput:
            ld a, 1
            ld (input_on), a
            call text_input_enable
            or a
            ret
c_setkey:                           ; AGI 4C3Dh
            ld hl, G_KEYMAP
            ld b, 39
csk_find:
            ld a, (hl)
            inc hl
            or (hl)
            dec hl
            jp z, csk_free
            inc hl
            inc hl
            inc hl
            inc hl
            djnz csk_find
            or a
            ret
csk_free:
            ld a, (c_args)
            ld (hl), a
            inc hl
            ld a, (c_args + 1)
            ld (hl), a
            inc hl
            ld a, (c_args + 2)
            ld (hl), a
            inc hl
            ld (hl), 0
            or a
            ret
c_echoline:
            call input_echo
            or a
            ret
c_cancelline:
            call input_cancel
            or a
            ret
c_closewindow:
            call text_close_window
            or a
            ret
c_version:                          ; AGI 7275h
            ld de, $0AA3
            call ds_message
            ld bc, $FFFF
            ld a, $FF
            call text_print
            ld a, (remake_credit)   ; the remake's own credit, one more box (not
            or a                    ; the PC's: test/lockstep.py turns it off)
            ret z
            ld hl, credit_text
            ld bc, $FFFF
            ld a, $FF
            call text_print
            or a
            ret
remake_credit: db 1
credit_text: db "Spectrum Next remake Dec 2026", 10, "       Claude Opus 5.5", 0

; ------------------------------------------------------------------ the debug commands (logic 52)

#ifdef VIEWER
c_showpri:                          ; (the viewer runs no logics: room for it)
c_objstatusv:
c_showmem:
            jp c_todo
#else

c_showpri:                          ; AGI 7254h: show.pri.screen
            call show_pri_picture   ; (the PC swaps the buffer's nibbles and shows
            call key_wait_enter_esc ; it, then swaps them back)
            call show_picture
            or a
            ret

c_objstatusv:                       ; AGI 71EEh: obj.status.v
            ld a, (c_args)
            call var_of
            ld (fmt_args), a
            ld hl, fmt_args + 1
            ld (hl), 0
            call obj_ix
            ld de, fmt_args + 2     ; then x, xsize, y, ysize (words), pri,
            ld a, O_X               ; stepsize (bytes)
            call os_word
            ld a, O_XSIZE
            call os_word
            ld a, O_Y
            call os_word
            ld a, O_YSIZE
            call os_word
            ld a, O_PRIORITY
            call os_byte
            ld a, O_STEP_SIZE
            call os_byte
            ld de, $1709            ; "Object %d:\nx: %d  xsize: %d..."
            jp fmt_print
; A = an offset in object IX: its word (or byte) to DE, DE moved on
os_word:
            call os_at
            ld a, (hl)
            ld (de), a
            inc de
            inc hl
            ld a, (hl)
            ld (de), a
            inc de
            ret
os_byte:
            call os_at
            ld a, (hl)
            ld (de), a
            inc de
            xor a
            ld (de), a
            inc de
            ret
os_at:
            push ix
            pop hl
            add a, l
            ld l, a
            ret nc
            inc h
            ret

; AGI 14BDh: show.mem. The PC's figures are its heap's. The Next has no
; heap (all the game is in memory from the start), so the remake shows the
; game data loaded now (its length in bytes), the most it has seen, and
; logic 0's length for "rm.0, etc.". heapsize is the PC's own, as the
; original shows it on a 640K PC. max script is the same as the PC's.
c_showmem:
            ld hl, 57744            ; heapsize
            ld (fmt_args), hl
            call mem_loaded         ; now
            ld (fmt_args + 2), hl
            ld de, (mem_max)        ; max
            or a
            sbc hl, de
            add hl, de
            jp c, sm_max
            ld (mem_max), hl
sm_max:
            ld hl, (mem_max)
            ld (fmt_args + 4), hl
            ld hl, 0                ; rm.0, etc.
            ld (ml_sum), hl
            xor a
            ld e, a
            call ml_add
            ld hl, (ml_sum)
            ld (fmt_args + 6), hl
            ld a, (script_max)      ; max script
            ld l, a
            ld h, 0
            ld (fmt_args + 8), hl
            ld de, $0A11            ; "heapsize: %u\nnow: %u  max: %u..."
            ; (falls through)

; DE = a C format in AGIDATA (only %d and %u: numbers from fmt_args on),
; in a message box, as the PC's sprintf then print (1CE8h)
fmt_print:
            call ds_message         ; HL = it, in msg_buf
            ld de, msg_buf2
            ld ix, fmt_args
fm_next:
            ld a, (hl)
            inc hl
            cp '%'
            jp z, fm_num
            ld (de), a
            inc de
            or a
            jp nz, fm_next
            ld hl, msg_buf2
            ld bc, $FFFF
            ld a, $FF
            call text_print
            or a
            ret
fm_num:
            inc hl                  ; (the d or u)
            push hl
            ld l, (ix + 0)
            ld h, (ix + 1)
            inc ix
            inc ix
            ld b, 0                 ; the digits, last first, on the stack
fm_div:
            push bc
            ld c, 10
            call div16_8
            pop bc
            push af
            inc b
            ld a, h
            or l
            jp nz, fm_div
fm_digit:
            pop af
            add a, '0'
            ld (de), a
            inc de
            djnz fm_digit
            pop hl
            jp fm_next

; HL = the length in bytes of the logics, pictures, views and sounds loaded
mem_loaded:
            ld hl, 0
            ld (ml_sum), hl
            ld a, (lg_count)
            or a
            jp z, ml_bits
            ld b, a
            ld ix, G_LOGICS
ml_logic:
            ld a, (ix + LG_NUM)
            ld e, 0
            call ml_add
            ld de, LG_SIZE
            add ix, de
            djnz ml_logic
ml_bits:
            ld hl, G_VIEW_IN        ; (then G_PIC_IN, G_SND_IN)
            ld e, 2
            call ml_table
            ld e, 1
            call ml_table
            ld e, 3
            call ml_table
            ld hl, (ml_sum)
            ret
; HL = 32 bytes of bits (a resource each), E = their type: HL past them
ml_table:
            ld c, 0
ml_byte:
            ld a, (hl)
            inc hl
            ld d, 8
ml_bit:
            rrca
            jp nc, ml_skip
            push af
            push hl
            push de
            ld a, c
            call ml_add
            pop de
            pop hl
            pop af
ml_skip:
            inc c
            dec d
            jp nz, ml_bit
            ld a, c
            or a
            jp nz, ml_byte
            ret
; A = a resource's number, E = its type (0-3): its length added to ml_sum.
; Keeps BC, DE, IX.
ml_add:
            push bc
            ld l, a                 ; INDEX's entry: A * 5 + E * 1280
            ld h, 0
            ld c, l
            ld b, h
            add hl, hl
            add hl, hl
            add hl, bc
            ld a, e
            add a, a
            add a, a
            add a, e
            add a, h
            ld h, a
            ld bc, WINDOW + IX_TABLES + 3
            add hl, bc
            nextreg $57, IDX_PAGE
            ld c, (hl)
            inc hl
            ld b, (hl)
            ld hl, (ml_sum)
            add hl, bc
            ld (ml_sum), hl
            pop bc
            ret

fmt_args:   ds 14
ml_sum:     dw 0
mem_max:    dw 0
#endif
c_pause:                            ; AGI 0257h
            ld a, 1
            ld (clock_paused), a
            call keys_flush
            call sound_stop
            ld de, $0C05
            call ds_message
            ld bc, $FFFF
            ld a, $FF
            call text_print
            xor a
            ld (clock_paused), a
            ret
c_quit:                             ; AGI 027Fh
            call sound_stop
            ld a, (c_args)
            cp 1
            jp z, cq_quit
            ld de, $05E3
            call ds_message
            ld bc, $FFFF
            ld a, $FF
            call text_print
            cp 1
            ret nz
cq_quit:
            ld a, 1
            ld (agi_quit), a
            scf
            ret

; AGI 2472h: restart.game: if the player says so (Enter; f16 skips the
; question), everything back to the start
c_restart:
            call sound_stop
            ld a, (G_FLAGS + 16)
            or a
            jp nz, crs_go
            ld de, $0AD3
            call ds_message
            ld bc, $FFFF
            ld a, $FF
            call text_print
            cp 1
            ret nz
crs_go:
            call input_cancel       ; AGI 3726h
            ld a, (G_FLAGS + F_SOUND)
            push af
            call objs_forget        ; AGI 1485h
            call agi_reset          ; AGI 0FA5h
            ld a, 1
            ld (G_FLAGS + F_RESTART), a
            pop af
            ld (G_FLAGS + F_SOUND), a
            ld hl, 0
            ld (agi_ticks), hl
            ld (agi_ticks + 2), hl
            ld a, (trace_logic)     ; AGI 24E7h
            or a
            call nz, logic_load_unrecorded
            call menu_enable_all    ; AGI 9247h
            scf
            ret

; AGI 5DF7h: show.obj: view n drawn at the bottom middle with its
; description in a box, then all as it was
c_showobjv:
            ld b, 1
            call args_v
c_showobj:
            ld a, (script_on)       ; AGI 5E1Bh: not noted for a restore
            push af
            xor a
            ld (script_on), a
            ld a, (c_args)
            ld hl, G_VIEW_IN
            call bit_of
            push af                 ; (loaded already?)
            ld a, (c_args)
            call view_load
            jp c, cso_out
            ld ix, G_SCRATCH
            push ix
            pop hl
            ld d, h
            ld e, l
            inc de
            ld (hl), 0
            ld bc, OBJ_SIZE - 1
            ldir
            ld a, (c_args)
            call obj_set_view
            ld a, 159               ; x = (159 - width) / 2
            sub (ix + O_XSIZE)
            srl a
            ld (ix + O_X), a
            ld (ix + O_Y), 167
            ld (ix + O_PRIORITY), 15
            set 2, (ix + O_FLAGS)   ; OF_FIX_PRI
            ld (ix + O_NUM), 255
            call buf_keep           ; AGI 9CF0h: what's under it kept
            call obj_draw_cel
            call cso_show
            ld e, T_VIEW            ; the view's description (bytes 3-4: where)
            ld a, (c_args)
            call res_find
            ld de, 3
            call res_seek
            call res_word
            ld hl, msg_buf
            ld (hl), 0
            ld a, d
            or e
            jp z, cso_text
            call res_seek           ; (HL goes)
            ld hl, msg_buf
            ld bc, 511
cso_copy:
            call res_byte
            ld (hl), a
            or a
            jp z, cso_text
            inc hl
            dec bc
            ld a, b
            or c
            jp nz, cso_copy
            ld (hl), a
cso_text:
            ld hl, msg_buf
            ld bc, $FFFF
            ld a, $FF
            call text_print
            call buf_back           ; AGI 9CF3h
            call cso_show
            pop af
            push af
            ld a, (c_args)
            call z, view_discard    ; (it wasn't loaded before)
cso_out:
            pop af
            pop af
            ld (script_on), a       ; AGI 5F5Ch
            or a
            ret
cso_show:                           ; the object's box onto the screen
            ld ix, G_SCRATCH
            ld b, (ix + O_X)
            ld a, (ix + O_Y)
            sub (ix + O_YSIZE)
            inc a
            ld c, a
            ld d, (ix + O_XSIZE)
            ld e, (ix + O_YSIZE)
            jp show_rect

; the screen buffer kept in pages KEEP_PAGE.. (show.obj), and back
buf_keep:
            xor a
            jp bk_go
buf_back:
            ld a, 1
bk_go:
            ld (bk_dir), a
            ld b, 0                 ; B: the page (0-3)
bk_page:
            ld a, b
            add a, KEEP_PAGE
            nextreg $57, a
            ld a, b                 ; the buffer's place: B * 2000h
            add a, a
            add a, a
            add a, a
            add a, a
            add a, a
            ld h, a
            ld l, 0
            ld de, WINDOW
            ld a, (bk_dir)
            or a
            jp z, bk_copy
            ex de, hl
bk_copy:
            push bc
            ld a, b
            cp 3
            ld bc, $2000
            jp c, bk_len
            ld bc, BUF_SIZE - 3 * $2000
bk_len:
            ldir
            pop bc
            inc b
            ld a, b
            cp 4
            jp c, bk_page
            ret
bk_dir:     db 0

; ------------------------------------------------------------------ menus (the menu itself: step 5)

; (the menus' code and lists are in an overlay: ov_menu.asm)
c_setmenu:
            ld hl, OVM_SET_MENU
            jp ov_menu
c_setmenuitem:
            ld hl, OVM_SET_ITEM
            jp ov_menu
c_submitmenu:
            ld hl, OVM_SUBMIT
            jp ov_menu
c_enableitem:
            ld a, 1
            jp cei_go
c_disableitem:
            xor a
cei_go:
            ld (ov_arg), a
            ld hl, OVM_ENABLE
            jp ov_menu
c_menuinput:                        ; AGI 92EAh: the menu comes up next cycle
            ld a, (G_FLAGS + F_MENU)
            or a
            ret z
            ld (menu_wanted), a
            xor a
            ret
menu_if_wanted:                     ; AGI 930Ah
            ld a, (menu_wanted)
            or a
            ret z
            ld hl, OVM_RUN
            jp ov_menu
menu_enable_all:                    ; AGI 9247h
            ld hl, OVM_ENABLE_ALL
            jp ov_menu
c_status:                           ; AGI 31D8h: the inventory screen
            ld hl, OVM_INVENTORY
            jp ov_menu
c_getstring:                        ; AGI 0C44h
            ld hl, OVM_GET_STRING
            jp ov_menu

; ------------------------------------------------------------------ overlays
;
; Code that doesn't fit in 8000h-DFFFh lives in pages of its own (ovl.asm)
; and is switched into slot 0 (0000h-1FFFh) while it runs, in place of the
; screen buffer's first page. Code there can call anything here; what here
; reads the buffer (show_rect, show_picture) puts its page back for a
; while (buf_in, buf_out).

ov_menu:
            ld a, OV_MENU
; A = the overlay's page, HL = where in it: run it (keeps A and carry back)
ov_enter:
            ld d, a
            ld a, (ov_cur)          ; (one overlay can call another)
            ld e, a
            push de
            ld a, d
            ld (ov_cur), a
            nextreg $50, a
            ld de, ov_leave
            push de
            jp (hl)
ov_leave:
            pop de                  ; E: the overlay before
            push af
            ld a, e
            ld (ov_cur), a
            or a
            jp nz, ol_page
            ld a, BUF_PAGE
ol_page:
            nextreg $50, a
            pop af
            ret
; the buffer's first page in slot 0, and the overlay back (keep everything)
buf_in:
            push af
            ld a, (ov_cur)
            or a
            jp z, bi_done
            nextreg $50, BUF_PAGE
bi_done:
            pop af
            ret
buf_out:
            push af
            ld a, (ov_cur)
            or a
            jp z, bi_done
            nextreg $50, a
            pop af
            ret

ov_cur:     db 0                    ; the overlay in slot 0 (0: none)
ov_arg:     db 0                    ; a number for it
menu_wanted: db 0                   ; DS:1D18

; ------------------------------------------------------------------ the script (what to load again after a restore)

; A = the type, C = the number: noted (AGI 6FEAh), in page SAVE_PAGE at
; SV_SCRIPT (through slot 7, put back after). Keeps BC, DE.
script_add:
            push bc
            push de
            ld b, a
            ld a, (script_on)       ; DS:1703
            or a
            jp z, sa_out
            ld a, (G_FLAGS + F_SCRIPT_BLOCKED)
            or a
            jp nz, sa_out
            ld a, (script_alloc)
            or a
            jp z, sa_full
            ld a, (script_size)
            ld e, a
            ld a, (script_count)
            cp e
            jp nc, sa_full
            ld l, a
            inc a
            ld (script_count), a
            push hl                 ; DS:1705: the most there have been (show.mem)
            ld hl, script_max
            cp (hl)
            jp c, sa_not_max
            ld (hl), a
sa_not_max:
            pop hl
            ld h, 0
            add hl, hl
            ld de, WINDOW + SV_SCRIPT
            add hl, de
            push bc
            ld a, $57
            call get_reg
            pop bc
            nextreg $57, SAVE_PAGE
            ld (hl), b
            inc hl
            ld (hl), c
            nextreg $57, a
sa_out:
            pop de
            pop bc
            ret
sa_full:                            ; (error 11 on the PC)
            pop de
            pop bc
            ld a, (script_size)
            ld b, a
            ld a, E_SCRIPT
            jp agi_fail
script_reset:                       ; AGI 6FB5h (and recording on: 6FA6h)
            ld a, (script_size)
            or a
            jp z, sr_none
            ld (script_alloc), a
sr_none:
            ld hl, 0
            ld (script_count), hl
            ld a, 1
            ld (script_on), a
            ret
c_scriptsize:                       ; AGI 70A3h
            ld a, (c_args)
            ld (script_size), a
            ld a, (script_on)
            push af
            call script_reset
            pop af
            ld (script_on), a
            or a
            ret
c_pushscript:                       ; AGI 70C4h
            ld hl, (script_count)
            ld (script_pushed), hl
            or a
            ret
c_popscript:                        ; AGI 70D6h
            ld hl, (script_pushed)
            ld (script_count), hl
            or a
            ret

script_on:  db 0                    ; DS:1703: noting what's loaded and drawn
script_alloc: db 0                  ; (the PC's buffer is made once)
script_count: dw 0                  ; DS:0143
script_pushed: dw 0                 ; DS:05E1
script_size: db 50                  ; DS:0141
script_max: db 0                    ; DS:1705

; ------------------------------------------------------------------ saved games (ov_save.asm)

c_savegame:                         ; AGI 2753h
            ld hl, OVS_SAVE
            jr ov_save
c_restoregame:                      ; AGI 2512h: carry (stop the logics) if it did
            ld hl, OVS_RESTORE
            jr ov_save
c_setgameid:                        ; AGI 0E7Eh
            ld hl, OVS_GAME_ID
ov_save:
            ld a, OV_SAVE
            jp ov_enter
; HL = a routine of the program, called from an overlay with the screen
; buffer's first page back in slot 0 (for what draws into the buffer)
ov_res_call:
            call buf_in
            call ov_jp_hl
            jp buf_out
ov_jp_hl:
            jp (hl)

c_op:       db 0
c_args:     ds 8
cmd_argc:   ds CMD_COUNT            ; DS:061D + 2: each action's arguments
