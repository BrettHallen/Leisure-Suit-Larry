; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; ov_menu.asm: an overlay (ovl.asm) with the menus (AGI 9056h-9636h) and
; the inventory screen (AGI 31D8h), after Remake_SDL3's text.c. It runs in
; slot 0, in place of the screen buffer's first page; its lists of menus
; and items live in its own page, so they stay put between calls.
;
; The PC keeps menus and items in circular lists; here they are tables in
; the order they were added, which walks the same way.

#include "defs.asm"
#include "data.asm"
#include "ovl.asm"
#include "../build/labels.asm"

            org $0000
            ds 16                   ; (0008h is esxDOS's RST: no code there)
            jp m_set_menu           ; 0010h
            jp m_set_item           ; 0013h
            jp m_submit             ; 0016h
            jp m_enable             ; 0019h
            jp m_enable_all         ; 001Ch
            jp m_run                ; 001Fh
            jp m_inventory          ; 0022h
            jp m_get_string         ; 0025h

MH_NAME     EQU 0                   ; a menu: its name (word)
MH_COL      EQU 2                   ; its column on row 0
MH_ON       EQU 3                   ; 1 if it has items
MH_FIRST    EQU 4                   ; its first item
MH_COUNT    EQU 5                   ; how many
MH_CUR      EQU 6                   ; the one picked last
MI_NAME     EQU 0                   ; an item: its name (word)
MI_ROW      EQU 2
MI_COL      EQU 3
MI_ON       EQU 4                   ; 1 if it can be picked
MI_CTL      EQU 5                   ; the controller it sets
MI_MENU     EQU 6                   ; its menu
MAX_MENUS   EQU 12
MAX_ITEMS   EQU 100

; ------------------------------------------------------------------ setting them up

m_set_menu:                         ; AGI 9056h
            ld a, (m_submitted)
            or a
            ret nz
            ld a, (m_nmenus)
            cp MAX_MENUS
            ret nc
            or a
            jp z, msm_first
            dec a                   ; the menu before with no items: off
            call m_menu_ix
            ld a, (ix + MH_COUNT)
            or a
            jp nz, msm_first
            ld (ix + MH_ON), 0
msm_first:
            ld a, (c_args)
            call m_name             ; DE = the name kept, A = its length
            push af
            ld a, (m_nmenus)
            call m_menu_ix
            ld (ix + MH_NAME), e
            ld (ix + MH_NAME + 1), d
            ld a, (m_next_col)
            ld (ix + MH_COL), a
            ld (ix + MH_ON), 1
            ld a, (m_nitems)
            ld (ix + MH_FIRST), a
            ld (ix + MH_CUR), a
            ld (ix + MH_COUNT), 0
            pop af                  ; the next one's column: after this one and a space
            inc a
            ld hl, m_next_col
            add a, (hl)
            ld (hl), a
            ld a, 1
            ld (m_item_row), a
            ld hl, m_nmenus
            inc (hl)
            or a
            ret

m_set_item:                         ; AGI 9108h
            ld a, (m_submitted)
            or a
            ret nz
            ld a, (m_nmenus)
            or a
            ret z
            ld a, (m_nitems)
            cp MAX_ITEMS
            ret nc
            ld a, (c_args)
            call m_name
            ld b, a                 ; B: its length
            push de
            ld a, (m_item_row)      ; the menu's first item sets the column
            cp 1
            jp nz, msi_col
            ld a, (m_nmenus)
            dec a
            call m_menu_ix
            ld a, (ix + MH_COL)
            ld c, a
            add a, b
            cp 39
            ld a, c
            jp c, msi_col_ok
            ld a, 39
            sub b
msi_col_ok:
            ld (m_item_col), a
msi_col:
            ld a, (m_nitems)
            call m_item_ix
            pop de
            ld (ix + MI_NAME), e
            ld (ix + MI_NAME + 1), d
            ld hl, m_item_row
            inc (hl)
            ld a, (hl)
            ld (ix + MI_ROW), a
            ld a, (m_item_col)
            ld (ix + MI_COL), a
            ld (ix + MI_ON), 1
            ld a, (c_args + 1)
            ld (ix + MI_CTL), a
            ld a, (m_nmenus)
            dec a
            ld (ix + MI_MENU), a
            call m_menu_ix
            inc (ix + MH_COUNT)
            ld hl, m_nitems
            inc (hl)
            or a
            ret

m_submit:                           ; AGI 91F3h
            ld a, (m_nmenus)
            or a
            jp z, ms_done
            dec a
            call m_menu_ix
            ld a, (ix + MH_COUNT)
            or a
            jp nz, ms_done
            ld (ix + MH_ON), 0
ms_done:
            ld a, 1
            ld (m_submitted), a
            or a
            ret

; AGI 9298h: the items for controller c_args on (ov_arg 1) or off (0)
m_enable:
            ld a, 1
            ld (me_all), a
            jp me_go
m_enable_all:                       ; AGI 9247h
            xor a
            ld (me_all), a
            inc a
            ld (ov_arg), a
me_go:
            ld a, (m_nitems)
            or a
            ret z
            ld b, a
            ld c, 0
me_item:
            ld a, c
            call m_item_ix
            push ix
            ld a, (ix + MI_MENU)
            call m_menu_ix
            ld a, (ix + MH_ON)
            pop ix
            or a
            jp z, me_next
            ld a, (me_all)
            or a
            jp z, me_set
            ld a, (c_args)
            cp (ix + MI_CTL)
            jp nz, me_next
me_set:
            ld a, (ov_arg)
            ld (ix + MI_ON), a
me_next:
            inc c
            djnz me_item
            or a
            ret
me_all:     db 0

; ------------------------------------------------------------------ the menu up (AGI 930Ah)

m_run:
            ld a, (m_submitted)
            or a
            jp z, mr_none
            ld a, (m_nmenus)
            or a
            jp nz, mr_go
mr_none:
            xor a
            ld (menu_wanted), a
            ret
mr_go:
            ld hl, win_row          ; (a message box's place, kept for after)
            ld de, m_win_keep
            ld bc, 8
            ldir
            ld a, (window_open)
            ld (m_win_open), a
            ld b, 0                 ; row 0 white, the menus' names on it
            ld c, 0
            ld a, 15
            call text_clear_lines
            xor a
mr_names:
            ld (m_i), a
            call m_menu_ix
            ld a, (ix + MH_ON)
            xor 1
            ld d, a                 ; (off: greyed)
            ld e, 0
            ld b, 0
            ld c, (ix + MH_COL)
            ld l, (ix + MH_NAME)
            ld h, (ix + MH_NAME + 1)
            call m_text
            ld a, (m_nmenus)
            ld b, a
            ld a, (m_i)
            inc a
            cp b
            jp c, mr_names
            ld a, (m_cur_menu)      ; DS:1D24: the menu open last time
            ld hl, m_nmenus
            cp (hl)
            jp c, mr_cur
            xor a
mr_cur:
            ld (m_si), a
            call m_menu_ix
            ld a, (ix + MH_CUR)
            ld (m_di), a
            call m_open
mr_wait:
            call m_wait_event       ; HL: the event (Z: the game stopped)
            jp z, mr_quit
            ld a, (hl)
            inc hl
            ld e, (hl)
            inc hl
            ld d, (hl)
            call event_numpad       ; AGI 46E8h
            cp EV_KEY
            jp nz, mr_not_key
            ld a, d
            or a
            jp nz, mr_next
            ld a, e
            cp $1B
            jp z, mr_close
            cp $0D
            jp nz, mr_next
            ld a, (m_di)            ; Enter: the item's controller, if it's on
            call m_item_ix
            ld a, (ix + MI_ON)
            or a
            jp z, mr_next
            ld e, (ix + MI_CTL)
            ld d, 0
            ld a, EV_CTRL
            call event_push
mr_close:
            call m_close
            ld a, (m_si)
            ld (m_cur_menu), a
            ld a, (status_on)
            or a
            jp z, mr_clear
            call text_status_update
            jp mr_done
mr_clear:
            ld b, 0
            ld c, 0
            xor a
            call text_clear_lines
mr_done:
            xor a
            ld (menu_wanted), a
mr_quit:
            ld hl, m_win_keep       ; the message box's place back
            ld de, win_row
            ld bc, 8
            ldir
            ld a, (m_win_open)
            ld (window_open), a
            or a
            ret
mr_not_key:
            cp EV_DIR
            jp nz, mr_next
            ld a, (m_si)
            call m_menu_ix
            ld a, (ix + MH_COUNT)
            or a
            jp z, mr_next
            ld a, (ix + MH_FIRST)
            ld (m_first), a
            add a, (ix + MH_COUNT)
            dec a
            ld (m_last), a
            ld a, e
            cp 1
            jp z, mr_up
            cp 2
            jp z, mr_top
            cp 4
            jp z, mr_bottom
            cp 5
            jp z, mr_down
            cp 3
            jp z, mr_other
            cp 6
            jp c, mr_next
            cp 9
            jp nc, mr_next
mr_other:                           ; 3, 6, 7, 8: another menu
            push af
            call m_close
            pop af
            ld hl, m_nmenus
            ld b, (hl)
            ld hl, m_si
            cp 3
            jp z, mr_right
            cp 7
            jp z, mr_left
            cp 6
            jp z, mr_end
            ld (hl), 0              ; 8: the first
            jp mr_opened
mr_end:
            ld a, b                 ; 6: the last
            dec a
            ld (hl), a
            jp mr_opened
mr_right:
            ld a, (hl)
            inc a
            cp b
            jp c, mr_r_ok
            xor a
mr_r_ok:
            ld (hl), a
            call m_menu_ix
            ld a, (ix + MH_ON)
            or a
            ld hl, m_si
            ld a, (m_nmenus)
            ld b, a
            ld a, (hl)
            jp z, mr_right
            jp mr_opened
mr_left:
            ld a, (hl)
            or a
            jp nz, mr_l_dec
            ld a, b
mr_l_dec:
            dec a
            ld (hl), a
            call m_menu_ix
            ld a, (ix + MH_ON)
            or a
            ld hl, m_si
            ld a, (m_nmenus)
            ld b, a
            jp z, mr_left
mr_opened:
            ld a, (m_si)
            call m_menu_ix
            ld a, (ix + MH_CUR)
            ld (m_di), a
            call m_open
            jp mr_next
mr_up:
            call m_item_off
            ld a, (m_di)
            ld hl, m_first
            cp (hl)
            jp nz, mr_up_dec
            ld a, (m_last)
            jp mr_item_set
mr_up_dec:
            dec a
            jp mr_item_set
mr_top:
            call m_item_off
            ld a, (m_first)
            jp mr_item_set
mr_bottom:
            call m_item_off
            ld a, (m_last)
            jp mr_item_set
mr_down:
            call m_item_off
            ld a, (m_di)
            ld hl, m_last
            cp (hl)
            jp nz, mr_down_inc
            ld a, (m_first)
            jp mr_item_set
mr_down_inc:
            inc a
mr_item_set:
            ld (m_di), a
            ld e, 1
            call m_item_draw
mr_next:
            ld a, (m_si)
            ld (m_cur_menu), a
            jp mr_wait

m_item_off:
            ld a, (m_di)
            ld e, 0
; A = an item, E = 1 to highlight it
m_item_draw:
            call m_item_ix
            ld a, (ix + MI_ON)
            xor 1
            ld d, a
            ld b, (ix + MI_ROW)
            ld c, (ix + MI_COL)
            ld l, (ix + MI_NAME)
            ld h, (ix + MI_NAME + 1)
            jp m_text

; AGI 9490h: menu m_si open: its name highlighted, its items in a box
m_open:
            ld a, (m_si)
            call m_menu_ix
            ld a, (ix + MH_ON)
            xor 1
            ld d, a
            ld e, 1
            ld b, 0
            ld c, (ix + MH_COL)
            ld l, (ix + MH_NAME)
            ld h, (ix + MH_NAME + 1)
            call m_text
            ld a, (m_si)
            call m_menu_ix
            ld a, (ix + MH_COUNT)
            or a
            ret z
            ld (m_count), a
            ld a, (ix + MH_FIRST)   ; AGI 95C4h: the box from the first item's width
            ld (m_i), a
            call m_item_ix
            ld l, (ix + MI_NAME)
            ld h, (ix + MI_NAME + 1)
            call str_len
            add a, a                ; w = length * 4 + 8 (160ths)
            add a, a
            add a, 8
            ld (win_w), a
            ld a, (m_count)         ; h = items * 8 + 16
            add a, a
            add a, a
            add a, a
            add a, 16
            ld (win_h), a
            ld a, (ix + MI_COL)     ; x = (column - 1) * 4
            dec a
            add a, a
            add a, a
            ld (win_x), a
            ld a, (pic_row)         ; y = (items + 2 - pic_row) * 8 + 7 - h + 1
            ld b, a
            ld a, (m_count)
            add a, 2
            sub b
            add a, a
            add a, a
            add a, a
            add a, 8
            ld hl, win_h
            sub (hl)
            ld (win_y), a
            ld a, 1
            ld (window_open), a
            ld a, C_BLACK
            call win_box
mo_items:
            ld a, (m_i)             ; the items, the one picked last highlighted
            ld e, 0
            ld hl, m_di
            cp (hl)
            jp nz, mo_draw
            inc e
mo_draw:
            call m_item_draw
            ld hl, m_i
            inc (hl)
            ld hl, m_count
            dec (hl)
            jp nz, mo_items
            ret

; AGI 94E2h: menu m_si closed, m_di its item for next time
m_close:
            ld a, (m_si)
            call m_menu_ix
            ld a, (m_di)
            ld (ix + MH_CUR), a
            ld a, (ix + MH_ON)
            xor 1
            ld d, a
            ld e, 0
            ld b, 0
            ld c, (ix + MH_COL)
            ld l, (ix + MH_NAME)
            ld h, (ix + MH_NAME + 1)
            call m_text
            jp text_close_window    ; AGI 5544h: what was under the box back

; B = row, C = column, HL = text, E = 1 to highlight it (white on black,
; AGI 9509h; else black on white, 955Eh), D = 1 to grey it (DS:0E9C)
m_text:
            ld a, d
            ld (tx_grey), a
            push hl
            push bc
            ld a, (attr_fg)
            ld (m_fg), a
            ld a, (attr_bg)
            ld (m_bg), a
            ld a, e
            or a
            ld b, 15
            ld a, 0
            jp nz, mt_attr
            ld b, 0
            ld a, 15
mt_attr:
            call text_set_attr
            pop bc
            pop hl
            call put_text
            xor a
            ld (tx_grey), a
            ld a, (m_fg)
            ld b, a
            ld a, (m_bg)
            jp text_set_attr

; AGI 4529h: HL = the next event, waiting for one (Z: the game stopped)
m_wait_event:
            call event_get
            ret nz
            call agi_stopped
            jp nz, mwe_stop
            ld a, 1
            call agi_wait
            jp m_wait_event
mwe_stop:
            xor a
            ret

; A = a message of the running logic: kept in the name store. DE = it,
; A = its length
m_name:
            call msg_get
            ld de, (m_store_at)
            push de
            ld b, 0
mn_copy:
            push hl                 ; (room left?)
            ld hl, m_store_end - 1
            or a
            sbc hl, de
            pop hl
            jp z, mn_end
            ld a, (hl)
            or a
            jp z, mn_end
            ld (de), a
            inc hl
            inc de
            inc b
            jp mn_copy
mn_end:
            xor a
            ld (de), a
            inc de
            ld (m_store_at), de
            pop de
            ld a, b
            ret

; A = a menu / an item: IX = its entry
m_menu_ix:
            ld ix, m_menus
            jp m_ix8
m_item_ix:
            ld ix, m_items
m_ix8:
            push de
            ld e, a
            ld d, 0
            ex de, hl
            add hl, hl
            add hl, hl
            add hl, hl
            ex de, hl
            add ix, de
            pop de
            ret

; ------------------------------------------------------------------ the inventory (AGI 31D8h)

INV_MAX     EQU 48

m_inventory:
            ld a, (attr_fg)         ; AGI 78C2h
            ld (m_inv_fg), a
            ld a, (attr_bg)
            ld (m_inv_bg), a
            ld b, 0
            ld a, 15
            call text_set_attr
            ld a, 1                 ; AGI 7603h: the white text screen
            call text_set_mode
            xor a
            ld (m_n), a
            ld (m_sel), a
            ld (m_i), a
            ld a, 2
            ld (m_row), a
            ld hl, m_store_inv
            ld (m_inv_at), hl
mi_item:                            ; AGI 3203h: the items carried
            ld a, (agi_nitems)
            ld b, a
            ld a, (m_i)
            cp b
            jp nc, mi_listed
            ld e, a
            ld d, 0
            ld hl, G_ITEMS
            add hl, de
            ld a, (hl)
            cp $FF
            jp nz, mi_next
            ld a, (m_n)
            cp INV_MAX
            jp nc, mi_listed
            ld a, (G_VARS + V_SEL_ITEM)
            ld b, a
            ld a, (m_i)
            cp b
            jp nz, mi_not_sel
            ld a, (m_n)
            ld (m_sel), a
mi_not_sel:
            ld a, (m_i)
            call item_name          ; HL: its name
            call m_inv_add
mi_next:
            ld hl, m_i
            inc (hl)
            jp mi_item
mi_listed:
            ld a, (m_n)
            or a
            jp nz, mi_draw
            ld hl, $0F16            ; none: "nothing" at column 16
            call m_ds_text
            call m_inv_add
            ld a, (m_n)
            dec a
            call m_inv_ix
            ld (ix + 3), 16
            ld (ix + 0), 0
mi_draw:
            ld hl, $0F1E            ; AGI 3346h: "You are carrying:"
            call m_ds_text
            ld b, 0
            ld c, 11
            call put_text
            xor a
mi_each:
            ld (m_i), a
            ld e, 0
            ld hl, m_sel
            cp (hl)
            jp nz, mi_plain
            ld a, (G_FLAGS + F_INV_SELECT)
            ld e, a
mi_plain:
            ld a, (m_i)
            call m_inv_draw
            ld a, (m_n)
            ld b, a
            ld a, (m_i)
            inc a
            cp b
            jp c, mi_each
            ld b, 0
            ld a, 15
            call text_set_attr
            ld a, (G_FLAGS + F_INV_SELECT)
            or a
            jp nz, mi_select
            ld hl, $0F55            ; "Press a key to return to the game"
            call m_ds_text
            ld b, 24
            ld c, 4
            call put_text
            call m_wait_event
            jp mi_done
mi_select:
            ld hl, $0F30
            call m_ds_text
            ld b, 24
            ld c, 2
            call put_text
mi_wait:
            call m_wait_event
            jp z, mi_done
            ld a, (hl)
            inc hl
            ld e, (hl)
            inc hl
            ld d, (hl)
            cp EV_KEY
            jp nz, mi_dir
            ld a, d
            or a
            jp nz, mi_wait
            ld a, e
            cp $0D
            jp z, mi_enter
            cp $1B
            jp nz, mi_wait
            ld a, $FF
            ld (G_VARS + V_SEL_ITEM), a
            jp mi_done
mi_enter:
            ld a, (m_sel)
            call m_inv_ix
            ld a, (ix + 0)
            ld (G_VARS + V_SEL_ITEM), a
            jp mi_done
mi_dir:                             ; AGI 33FCh: the arrows move the highlight
            cp EV_DIR
            jp nz, mi_wait
            ld a, (m_sel)
            ld b, a
            ld a, e
            cp 1
            jp z, mi_up
            cp 3
            jp z, mi_right
            cp 5
            jp z, mi_down
            cp 7
            jp nz, mi_wait
            ld a, b                 ; left: one before
            dec a
            jp mi_to
mi_up:
            ld a, b
            sub 2
            jp mi_to
mi_right:
            ld a, b
            inc a
            jp mi_to
mi_down:
            ld a, b
            add a, 2
mi_to:
            ld hl, m_n              ; (off the list: stays)
            cp (hl)
            jp nc, mi_wait
            cp b
            jp z, mi_wait
            ld (m_to), a            ; AGI 3464h
            ld e, 1
            call m_inv_draw
            ld a, (m_sel)
            ld e, 0
            call m_inv_draw
            ld a, (m_to)
            ld (m_sel), a
            jp mi_wait
mi_done:
            ld a, (m_inv_fg)        ; AGI 78FCh, 7804h
            ld b, a
            ld a, (m_inv_bg)
            call text_set_attr
            xor a
            call text_set_mode
            or a
            ret

; HL = an item's name: onto the list (two to a row, the second ending at
; column 38)
m_inv_add:
            ld de, (m_inv_at)
            push de
            call str_copy
            inc de
            ld (m_inv_at), de
            ld a, (m_n)
            call m_inv_ix
            pop de
            ld (ix + 1), e
            ld (ix + 2), d
            ld a, (m_i)
            ld (ix + 0), a
            ld a, (m_row)
            ld (ix + 4), a
            ld a, (m_n)
            and 1
            jp nz, mia_second
            ld (ix + 3), 1
            jp mia_done
mia_second:
            ld hl, m_row
            inc (hl)
            ex de, hl
            call str_len
            ld b, a
            ld a, 39
            sub b
            ld (ix + 3), a
mia_done:
            ld hl, m_n
            inc (hl)
            ret

; A = an entry, E = 1 to highlight it: drawn
m_inv_draw:
            call m_inv_ix
            ld a, e
            or a
            ld b, 15
            ld a, 0
            jp nz, mid_attr
            ld b, 0
            ld a, 15
mid_attr:
            call text_set_attr
            ld b, (ix + 4)
            ld c, (ix + 3)
            ld l, (ix + 1)
            ld h, (ix + 2)
            jp put_text

; A = an entry: IX = it (item, name word, column, row; 5 bytes)
m_inv_ix:
            ld ix, m_inv
            push de
            ld e, a
            ld d, 0
            add ix, de
            add ix, de
            add ix, de
            add ix, de
            add ix, de
            pop de
            ret

; HL = a place in AGIDATA.OVL (DS:xxxx): its text copied here, HL = it
m_ds_text:
            ld a, (ds_page)
            nextreg $57, a
            ld de, WINDOW
            add hl, de
            ld de, m_tmp
            push de
            call str_copy
            pop hl
            ret

; ------------------------------------------------------------------ get.string (AGI 0C44h)

; c_args: the string, the prompt (a message), row (25 or more: nothing
; shown), column, the most letters - 1. Typed until Enter (kept) or Esc.
m_get_string:
            ld a, (c_args)
            cp 24
            jp c, mgs_ok
            ld b, a
            ld a, 12                ; (agi.asm E_STRING)
            jp agi_fail
mgs_ok:
            call string_addr
            ld (hl), 0
            ld (m_dst), hl
            ld a, (c_args + 4)
            inc a
            cp 41
            jp c, mgs_max
            ld a, 40
mgs_max:
            ld (m_max), a
            ld a, (c_args + 2)
            cp 25
            jp c, mgs_row
            ld a, $FF
mgs_row:
            ld (m_grow), a
            ld a, (c_args + 1)
            call msg_get
            ld a, 40                ; (text.asm TEXT_COLS)
            call msg_format
            ld hl, fmt_buf
            ld de, m_prompt
            ld bc, 199
            call m_copy_n
            xor a
            ld (m_len), a
            ld (m_line), a
mgs_show:
            ld a, (m_grow)
            cp $FF
            jp z, mgs_key
            ld b, a
            ld c, a
            xor a
            call text_clear_lines
            ld a, (m_grow)
            ld b, a
            ld a, (c_args + 3)
            ld c, a
            ld hl, m_prompt
            call put_text
            ld hl, m_line
            call put_text
mgs_key:
            call key_wait_any       ; HL: the key
            ld a, h
            or a
            jp nz, mgs_letter
            ld a, l
            cp 3
            jp z, mgs_clear
            cp $18
            jp z, mgs_clear
            cp 8
            jp z, mgs_back
            cp $0D
            jp z, mgs_enter
            cp $1B
            jp z, mgs_esc
mgs_letter:                         ; (the key's low byte, as the PC)
            ld a, (m_max)
            dec a
            ld b, a
            ld a, (m_len)
            cp b
            jp nc, mgs_next
            ld e, a
            ld d, 0
            push hl
            ld hl, m_line
            add hl, de
            pop de
            ld (hl), e
            inc hl
            ld (hl), 0
            ld hl, m_len
            inc (hl)
            jp mgs_next
mgs_clear:
            xor a
            ld (m_len), a
            ld (m_line), a
            jp mgs_next
mgs_back:
            ld a, (m_len)
            or a
            jp z, mgs_next
            dec a
            ld (m_len), a
            ld e, a
            ld d, 0
            ld hl, m_line
            add hl, de
            ld (hl), 0
mgs_next:
            call agi_stopped
            jp nz, mgs_esc
            jp mgs_show
mgs_enter:
            ld hl, m_line
            ld de, (m_dst)
            call str_copy
mgs_esc:
            call text_input_redraw
            or a
            ret

; HL to DE, at most BC letters and a 0
m_copy_n:
            ld a, (hl)
            ld (de), a
            or a
            ret z
            inc hl
            inc de
            dec bc
            ld a, b
            or c
            jp nz, m_copy_n
            ld (de), a
            ret

m_dst:      dw 0
m_max:      db 0
m_grow:     db 0
m_len:      db 0
m_line:     ds 41
m_prompt:   ds 200

; ------------------------------------------------------------------ the lists

m_nmenus:   db 0
m_nitems:   db 0
m_submitted: db 0                   ; DS:1D20
m_next_col: db 1                    ; DS:1D1A
m_item_row: db 0                    ; DS:1D1C
m_item_col: db 0                    ; DS:1D1E
m_cur_menu: db 0                    ; DS:1D24
m_si:       db 0
m_di:       db 0
m_i:        db 0
m_count:    db 0
m_first:    db 0
m_last:     db 0
m_fg:       db 0
m_bg:       db 0
m_win_keep: ds 8
m_win_open: db 0
m_n:        db 0
m_sel:      db 0
m_to:       db 0
m_row:      db 0
m_inv_fg:   db 0
m_inv_bg:   db 0
m_inv_at:   dw 0
m_store_at: dw m_store
m_tmp:      ds 80
m_menus:    ds MAX_MENUS * 8
m_items:    ds MAX_ITEMS * 8
m_inv:      ds INV_MAX * 5
m_store_inv: ds INV_MAX * 20        ; the names carried, for the screen
m_store:    ds 1600                 ; the menus' and items' names
m_store_end:
ov_end:
