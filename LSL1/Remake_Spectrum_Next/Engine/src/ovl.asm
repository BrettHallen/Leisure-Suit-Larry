; Leisure Suit Larry in the Land of the Lounge Lizards (1987) - Spectrum Next remake
; Dec 2026 using Claude Opus 5.5
; "Guided" by Brett Hallen
; Original game by Al Lowe (Sierra On-Line)
;
; ovl.asm: the overlays, code in pages of its own switched into slot 0
; (0000h-1FFFh) while it runs (cmds.asm ov_enter). Each starts with a table
; of jumps at 0010h (0000h-000Fh left alone: 0008h is esxDOS's RST), so the
; program and the overlay are built apart: build.sh assembles the program,
; then each overlay with the program's labels (build/labels.asm).

OV_MENU         EQU 6               ; ov_menu.asm: menus and the inventory screen

OVM_SET_MENU    EQU $10             ; set.menu (c_args: the message)
OVM_SET_ITEM    EQU $13             ; set.menu.item (the message, the controller)
OVM_SUBMIT      EQU $16             ; submit.menu
OVM_ENABLE      EQU $19             ; enable.item / disable.item (c_args: the controller; ov_arg 1 / 0)
OVM_ENABLE_ALL  EQU $1C             ; all items on (restart, restore)
OVM_RUN         EQU $1F             ; the menu up, until Enter or Esc
OVM_INVENTORY   EQU $22             ; status: the inventory screen
OVM_GET_STRING  EQU $25             ; get.string (c_args: the string, message, row, column, length)

OV_DEBUG        EQU 9               ; ov_debug.asm: Sierra's trace window (the PC's Scroll Lock)

OVD_TOGGLE      EQU $10             ; the key: the window up, or away
OVD_ON          EQU $13             ; trace.on
OVD_ACTION      EQU $16             ; an action's line (c_op, c_args)
OVD_TEST        EQU $19             ; a test's line (ov_arg: what it gave; trace_op, trace_pc, trace_page)

OV_SAVE         EQU 7               ; ov_save.asm: saving and restoring games (its data: page SAVE_PAGE)

OVS_INIT        EQU $10             ; at the start: DS as AGIDATA.OVL has it, the script empty
OVS_SAVE        EQU $13             ; save.game
OVS_RESTORE     EQU $16             ; restore.game: carry if it did
OVS_GAME_ID     EQU $19             ; set.game.id (c_args: the message)
