"""The AGI v2.917 logic command set: names and argument types.

Names follow the community "AGI Specs" naming. Argument counts and which
arguments are variables were checked against the interpreter's own tables
in AGIDATA.OVL (actions at DS:061D, conditions at DS:08F5; 4 bytes each:
handler offset, argument count, bitmask with bit 7 = first argument is a
variable). Run agi_logic.py --verify to repeat that check.

Three entries in Sierra's table disagree with the community specs: put's
room argument is marked as a number, and put.v and show.obj.v have their
variable bit in the wrong place (bit 0). The masks are only used by the
interpreter's trace window, so these slips never mattered in play. We follow
the table for put, and the specs (both arguments variables) for the other two.

Argument type letters:
  n number   v variable   f flag   m message   o screen object
  i inventory item   s string   w word group   c menu controller
"""

ACTIONS = [
    ('return', ''), ('increment', 'v'), ('decrement', 'v'), ('assignn', 'vn'),
    ('assignv', 'vv'), ('addn', 'vn'), ('addv', 'vv'), ('subn', 'vn'),
    ('subv', 'vv'), ('lindirectv', 'vv'), ('rindirect', 'vv'), ('lindirectn', 'vn'),
    ('set', 'f'), ('reset', 'f'), ('toggle', 'f'), ('set.v', 'v'),
    ('reset.v', 'v'), ('toggle.v', 'v'), ('new.room', 'n'), ('new.room.v', 'v'),
    ('load.logics', 'n'), ('load.logics.v', 'v'), ('call', 'n'), ('call.v', 'v'),
    ('load.pic', 'v'), ('draw.pic', 'v'), ('show.pic', ''), ('discard.pic', 'v'),
    ('overlay.pic', 'v'), ('show.pri.screen', ''), ('load.view', 'n'), ('load.view.v', 'v'),
    ('discard.view', 'n'), ('animate.obj', 'o'), ('unanimate.all', ''), ('draw', 'o'),
    ('erase', 'o'), ('position', 'onn'), ('position.v', 'ovv'), ('get.posn', 'ovv'),
    ('reposition', 'ovv'), ('set.view', 'on'), ('set.view.v', 'ov'), ('set.loop', 'on'),
    ('set.loop.v', 'ov'), ('fix.loop', 'o'), ('release.loop', 'o'), ('set.cel', 'on'),
    ('set.cel.v', 'ov'), ('last.cel', 'ov'), ('current.cel', 'ov'), ('current.loop', 'ov'),
    ('current.view', 'ov'), ('number.of.loops', 'ov'), ('set.priority', 'on'), ('set.priority.v', 'ov'),
    ('release.priority', 'o'), ('get.priority', 'ov'), ('stop.update', 'o'), ('start.update', 'o'),
    ('force.update', 'o'), ('ignore.horizon', 'o'), ('observe.horizon', 'o'), ('set.horizon', 'n'),
    ('object.on.water', 'o'), ('object.on.land', 'o'), ('object.on.anything', 'o'), ('ignore.objs', 'o'),
    ('observe.objs', 'o'), ('distance', 'oov'), ('stop.cycling', 'o'), ('start.cycling', 'o'),
    ('normal.cycle', 'o'), ('end.of.loop', 'of'), ('reverse.cycle', 'o'), ('reverse.loop', 'of'),
    ('cycle.time', 'ov'), ('stop.motion', 'o'), ('start.motion', 'o'), ('step.size', 'ov'),
    ('step.time', 'ov'), ('move.obj', 'onnnf'), ('move.obj.v', 'ovvvf'), ('follow.ego', 'onf'),
    ('wander', 'o'), ('normal.motion', 'o'), ('set.dir', 'ov'), ('get.dir', 'ov'),
    ('ignore.blocks', 'o'), ('observe.blocks', 'o'), ('block', 'nnnn'), ('unblock', ''),
    ('get', 'i'), ('get.v', 'v'), ('drop', 'i'), ('put', 'in'),
    ('put.v', 'vv'), ('get.room.v', 'vv'), ('load.sound', 'n'), ('sound', 'nf'),
    ('stop.sound', ''), ('print', 'm'), ('print.v', 'v'), ('display', 'nnm'),
    ('display.v', 'vvv'), ('clear.lines', 'nnn'), ('text.screen', ''), ('graphics', ''),
    ('set.cursor.char', 'm'), ('set.text.attribute', 'nn'), ('shake.screen', 'n'), ('configure.screen', 'nnn'),
    ('status.line.on', ''), ('status.line.off', ''), ('set.string', 'sm'), ('get.string', 'smnnn'),
    ('word.to.string', 'sw'), ('parse', 's'), ('get.num', 'mv'), ('prevent.input', ''),
    ('accept.input', ''), ('set.key', 'nnc'), ('add.to.pic', 'nnnnnnn'), ('add.to.pic.v', 'vvvvvvv'),
    ('status', ''), ('save.game', ''), ('restore.game', ''), ('init.disk', ''),
    ('restart.game', ''), ('show.obj', 'n'), ('random', 'nnv'), ('program.control', ''),
    ('player.control', ''), ('obj.status.v', 'v'), ('quit', 'n'), ('show.mem', ''),
    ('pause', ''), ('echo.line', ''), ('cancel.line', ''), ('init.joy', ''),
    ('toggle.monitor', ''), ('version', ''), ('script.size', 'n'), ('set.game.id', 'm'),
    ('log', 'm'), ('set.scan.start', ''), ('reset.scan.start', ''), ('reposition.to', 'onn'),
    ('reposition.to.v', 'ovv'), ('trace.on', ''), ('trace.info', 'nnn'), ('print.at', 'mnnn'),
    ('print.at.v', 'vnnn'), ('discard.view.v', 'v'), ('clear.text.rect', 'nnnnn'), ('set.upper.left', 'nn'),
    ('set.menu', 'm'), ('set.menu.item', 'mc'), ('submit.menu', ''), ('enable.item', 'c'),
    ('disable.item', 'c'), ('menu.input', ''), ('show.obj.v', 'v'), ('open.dialogue', ''),
    ('close.dialogue', ''), ('mul.n', 'vn'), ('mul.v', 'vv'), ('div.n', 'vn'),
    ('div.v', 'vv'), ('close.window', ''), ('set.simple', 'n'), ('push.script', ''),
    ('pop.script', ''), ('hold.key', ''),
]

CONDITIONS = [
    ('false', ''), ('equaln', 'vn'), ('equalv', 'vv'), ('lessn', 'vn'),
    ('lessv', 'vv'), ('greatern', 'vn'), ('greaterv', 'vv'), ('isset', 'f'),
    ('isset.v', 'v'), ('has', 'i'), ('obj.in.room', 'iv'), ('posn', 'onnnn'),
    ('controller', 'c'), ('have.key', ''), ('said', '*'), ('compare.strings', 'ss'),
    ('obj.in.box', 'onnnn'), ('center.posn', 'onnnn'), ('right.posn', 'onnnn'),
]

# Interpreter-defined variables and flags (AGI Specs; confirmed by how LSL1 uses them).
SYSTEM_VARS = {
    0: 'room_no', 1: 'prev_room_no', 2: 'ego_edge_code', 3: 'score',
    4: 'object_touching_edge', 5: 'object_edge_code', 6: 'ego_dir', 7: 'max_score',
    8: 'free_memory', 9: 'unknown_word_no', 10: 'cycle_delay', 11: 'clock_seconds',
    12: 'clock_minutes', 13: 'clock_hours', 14: 'clock_days', 15: 'joystick_sensitivity',
    16: 'ego_view_no', 17: 'error_code', 18: 'error_info', 19: 'key_pressed',
    20: 'computer_type', 21: 'window_close_time', 22: 'sound_type', 23: 'sound_volume',
    24: 'input_length', 25: 'selected_item', 26: 'monitor_type',
}
SYSTEM_FLAGS = {
    0: 'ego_on_water', 1: 'ego_hidden', 2: 'input_received', 3: 'ego_touched_trigger',
    4: 'input_parsed', 5: 'new_room', 6: 'game_restarted', 7: 'script_buffer_blocked',
    8: 'joystick_sensitivity_set', 9: 'sound_on', 10: 'trace_enabled', 11: 'logic0_first_time',
    12: 'game_restored', 13: 'inventory_select_enabled', 14: 'menu_enabled', 15: 'print_mode_noclose',
}
