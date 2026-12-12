/* cmds.c - the logic actions: a port of the handlers listed in the table
 * at DS:061D of the AGI v2.917 interpreter (4 bytes each: handler, number
 * of arguments, which arguments are variables). Each case names the
 * original handler (AGI xxxxh).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "agi.h"
#include "trace.h"
#include "cmds.h"
#include "herc.h"
#include "save.h"
#include "sound.h"
#include "text.h"

static const char *const names[] = {
    "return", "increment", "decrement", "assignn", "assignv", "addn", "addv", "subn", "subv",
    "lindirectv", "rindirect", "lindirectn", "set", "reset", "toggle", "set.v", "reset.v",
    "toggle.v", "new.room", "new.room.v", "load.logics", "load.logics.v", "call", "call.v",
    "load.pic", "draw.pic", "show.pic", "discard.pic", "overlay.pic", "show.pri.screen",
    "load.view", "load.view.v", "discard.view", "animate.obj", "unanimate.all", "draw", "erase",
    "position", "position.v", "get.posn", "reposition", "set.view", "set.view.v", "set.loop",
    "set.loop.v", "fix.loop", "release.loop", "set.cel", "set.cel.v", "last.cel", "current.cel",
    "current.loop", "current.view", "number.of.loops", "set.priority", "set.priority.v",
    "release.priority", "get.priority", "stop.update", "start.update", "force.update",
    "ignore.horizon", "observe.horizon", "set.horizon", "object.on.water", "object.on.land",
    "object.on.anything", "ignore.objs", "observe.objs", "distance", "stop.cycling",
    "start.cycling", "normal.cycle", "end.of.loop", "reverse.cycle", "reverse.loop",
    "cycle.time", "stop.motion", "start.motion", "step.size", "step.time", "move.obj",
    "move.obj.v", "follow.ego", "wander", "normal.motion", "set.dir", "get.dir",
    "ignore.blocks", "observe.blocks", "block", "unblock", "get", "get.v", "drop", "put",
    "put.v", "get.room.v", "load.sound", "sound", "stop.sound", "print", "print.v", "display",
    "display.v", "clear.lines", "text.screen", "graphics", "set.cursor.char",
    "set.text.attribute", "shake.screen", "configure.screen", "status.line.on",
    "status.line.off", "set.string", "get.string", "word.to.string", "parse", "get.num",
    "prevent.input", "accept.input", "set.key", "add.to.pic", "add.to.pic.v", "status",
    "save.game", "restore.game", "init.disk", "restart.game", "show.obj", "random",
    "program.control", "player.control", "obj.status.v", "quit", "show.mem", "pause",
    "echo.line", "cancel.line", "init.joy", "toggle.monitor", "version", "script.size",
    "set.game.id", "log", "set.scan.start", "reset.scan.start", "reposition.to",
    "reposition.to.v", "trace.on", "trace.info", "print.at", "print.at.v", "discard.view.v",
    "clear.text.rect", "set.upper.left", "set.menu", "set.menu.item", "submit.menu",
    "enable.item", "disable.item", "menu.input", "show.obj.v", "open.dialogue",
    "close.dialogue", "mul.n", "mul.v", "div.n", "div.v", "close.window", "set.simple",
    "push.script", "pop.script", "hold.key",
};

const char *cmd_name(int op)
{
    return op >= 0 && op < (int)(sizeof names / sizeof names[0]) ? names[op] : "?";
}

/* ---- pictures (AGI 49E8h list, 4A3Bh load, 4ACFh draw, 4B3Bh overlay) ---- */

static uint8_t pic_loaded[256];
static int pic_shown;           /* DS:120E: the picture is on the screen */

void pictures_forget(void) { memset(pic_loaded, 0, sizeof pic_loaded); }

static void pic_load(int n)
{
    if (pic_loaded[n]) return;
    script_add(2, n);                                       /* AGI 4A58h */
    if (!game_resource(G.game, RES_PICTURE, n, NULL)) {
        agi_fail("picture %d is missing", n);
        return;
    }
    objs_erase_all();
    pic_loaded[n] = 1;
    objs_draw_all();
}

static void pic_draw(int n, int overlay)
{
    size_t len;
    const uint8_t *d;
    if (!overlay) G.picture = n;
    if (!pic_loaded[n]) { agi_fail("picture %d isn't loaded", n); return; }   /* error 12h */
    script_add(overlay ? 8 : 4, n);                         /* AGI 4AF8h, 4B60h */
    d = game_resource(G.game, RES_PICTURE, n, &len);
    objs_erase_all();
    if (!overlay) picture_clear(G.pic);                     /* AGI 637Eh */
    picture_draw_cga(G.pic, d, len, &G.tables,                  /* AGI 55BDh */
                     G.display_type <= 1 ? G.display_type + 1 : 0);   /* (original: machine 0 only) */
    herc_convert();                                         /* AGI 63A0h */
    objs_draw_all();
    if (overlay) objs_note_moves_all();
    pic_shown = 0;
}

int picture_on_screen(void) { return pic_shown; }

/* ---- inventory (OBJECT: AGI 7546h checks the number, error 17h) ---- */

static int item_arg(int n)
{
    if (n >= G.nitems) {
        agi_fail("inventory item %d is out of range", n);
        return 0;
    }
    return n;
}

/* ---- objects ---- */

static agi_obj *O(int n)
{
    if (n >= G.nobjs) {
        agi_fail("object %d is out of range", n);
        return &G.obj[0];
    }
    return &G.obj[n];
}

static int is_ego(const agi_obj *o) { return o == &G.obj[0]; }

static void reposition_axis(int16_t *v, int8_t d)           /* AGI 7C20h */
{
    if (d < 0 && *v < -d) *v = 0;
    else *v = (int16_t)(*v + d);
}

static void add_to_pic(int view, int loop, int cel, int x, int y, int pri)   /* AGI 2D52h */
{
    agi_obj *o = &G.scratch;
    script_add(5, 0);                                       /* AGI 2D5Eh */
    script_add(view, loop);
    script_add(cel, x);
    script_add(y, pri);
    memset(o, 0, sizeof *o);        /* DS:0EAC: an object record of its own, number 0 */
    obj_set_view(o, view);
    obj_set_loop(o, loop);
    obj_set_cel(o, cel);
    o->prev_cel_ofs = o->cel_ofs;
    o->x = o->prev_x = (int16_t)x;
    o->y = o->prev_y = (int16_t)y;
    o->flags = OF_IGNORE_HORIZ | OF_FIXED_PRI | OF_IGNORE_OBJS;
    o->priority = 15;
    obj_fix_position(o);
    if ((pri & 0x0F) == 0) o->flags = OF_IGNORE_HORIZ;
    o->priority = (uint8_t)pri;
    objs_erase_all();
    obj_add_to_pic(o);
    objs_draw_all();
}

/* AGI 10D0h: forget every logic but the first loaded (logic 0), and
 * every view, picture and sound. */
static void resources_forget(void)
{
    for (int i = 1; i < 256; i++)
        if (G.logic[i].data) logic_unload(i);
    views_forget();
    pictures_forget();
    sound_forget();
}

void game_reload(void);

/* Remake addition: switch the display (v26) in the middle of a game. The
 * original picked it once at start-up; here the room is loaded and drawn
 * again the way restoring a saved game does (AGI 6755h). Call it between
 * cycles. */
void game_set_display(int display_type)
{
    int old = G.display_type;
    if (display_type == old)
        return;
    if (display_type == 2 && !agi_herc_font())
        return;                                             /* no HGC_FONT: stay as we are */
    G.display_type = display_type;
    G.var[V_MONITOR] = (uint8_t)display_type;
    text_display_changed(old);
    save_logic_snapshot();      /* keep each logic's scan start (the table may be from an old save) */
    game_reload();
}

/* Remake addition (Alt+S): the game goes on as if it had been started on
 * another machine (0 PC, 2 Tandy). What a Tandy start does differently is
 * set again the way restoring a game sets it (AGI 2753h area), and the keys
 * logic 51 maps only on a Tandy (=, + louder, - softer: c38/c39) are added
 * or taken away. Call it between cycles. */
void game_set_machine(int m)
{
    static const uint16_t tandy_keys[3][2] = { { 61, 38 }, { 45, 39 }, { 43, 38 } };
    if (m == G.machine)
        return;
    sound_stop();                                           /* (on the old hardware) */
    G.machine = m;
    G.var[V_COMPUTER] = (uint8_t)m;
    if (m == 0) {
        G.var[V_SOUND_TYPE] = 1;
        flag_reset(F_LOGIC0_FIRST);
    } else {
        G.var[V_SOUND_TYPE] = 3;
        flag_set(F_LOGIC0_FIRST);
    }
    int n = 0;
    for (int i = 0; i < 39 && G.key_map[i][0]; i++) {       /* drop the Tandy keys */
        int drop = 0;
        for (int k = 0; k < 3; k++)
            if (G.key_map[i][0] == tandy_keys[k][0] && G.key_map[i][1] == tandy_keys[k][1]) drop = 1;
        if (!drop) { G.key_map[n][0] = G.key_map[i][0]; G.key_map[n][1] = G.key_map[i][1]; n++; }
    }
    for (int i = n; i < 39; i++) G.key_map[i][0] = G.key_map[i][1] = 0;
    if (m == 2)
        for (int k = 0; k < 3 && n < 39; k++, n++) {
            G.key_map[n][0] = tandy_keys[k][0];
            G.key_map[n][1] = tandy_keys[k][1];
        }
}

/* toggle.monitor (AGI 7885h, Ctrl-R "Graphics Mode" in LSL1's menu): on a
 * PC with CGA, outside room 0, swap composite and RGB and draw everything
 * again the way restoring does. v26 is left as it was. */
static void toggle_monitor(void)
{
    if (G.machine != 0 || G.var[0] == 0 || G.display_type == 3 || G.display_type == 2)
        return;
    save_logic_snapshot();                                  /* AGI 1364h */
    int old = G.display_type;
    G.display_type ^= 1;                                    /* DS:1128 */
    text_display_changed(old);
    memset(G.pic, 0x40, sizeof G.pic);                      /* AGI 5460h: 518Fh */
    game_reload();                                          /* AGI 6755h */
}

/* AGI 6755h: after restoring a game, load and draw again what the script
 * says, then put the objects back on the screen. */
void game_reload(void)
{
    static uint16_t was[AGI_MAX_OBJS];
    sound_stop();                                           /* AGI 516Ch */
    resources_forget();
    script_recording(0);                                    /* AGI 6F97h */
    for (int i = 0; i < G.nobjs; i++) {
        agi_obj *o = &G.obj[i];
        o->num = (uint8_t)o->x;         /* the original keeps x in num and the flags in x */
        was[i] = o->flags;
        if (o->flags & OF_ANIMATED) {
            o->flags &= ~OF_DRAWN;
            o->flags |= OF_UPDATE;
        }
    }
    objs_forget();                                          /* AGI 1485h */
    pic_shown = 0;
    for (int i = 0; i < script_count(); i++) {             /* AGI 67AEh */
        const uint8_t *e = script_entry(i);
        int n = e[1];
        switch (e[0]) {
        case 0: logic_load(n); save_logic_scan(n); break;
        case 1: view_load(n); break;
        case 2: pic_load(n); break;
        case 3: sound_load(n); break;
        case 4: pic_draw(n, 0); break;
        case 5:
            if (i + 3 < script_count()) {
                const uint8_t *a = script_entry(i + 1), *b = script_entry(i + 2), *c = script_entry(i + 3);
                add_to_pic(a[0], a[1], b[0], b[1], c[0], c[1]);
            }
            i += 3;
            break;
        case 6:
            if (pic_loaded[n]) { objs_erase_all(); pic_loaded[n] = 0; objs_draw_all(); }
            break;
        case 7: view_discard(n); break;
        case 8: pic_draw(n, 1); break;
        default: break;
        }
    }
    script_recording(1);                                    /* AGI 6FA6h */
    for (int i = 0; i < G.nobjs; i++) {                     /* AGI 6863h */
        agi_obj *o = &G.obj[i];
        o->x = o->num;
        o->num = (uint8_t)i;
        if (view_loaded[o->view]) {
            int same = o->prev_cel_ofs == o->cel_ofs;   /* (stand-ins: see obj_unpack) */
            obj_set_view(o, o->view);
            if (same) o->prev_cel_ofs = o->cel_ofs;
        }
        if (was[i] & OF_ANIMATED) {
            if (was[i] & OF_DRAWN) {
                obj_draw(o);
                if (o->motion == 2) o->parm[2] = 0xFF;
            }
            if ((was[i] & (OF_UPDATE | OF_DRAWN)) == OF_DRAWN)
                obj_stop_update(o);
            o->flags = was[i];          /* (only animated ones get their flags back) */
        }
    }
    input_cancel();                                         /* AGI 3726h */
    text_picture_shown();                                   /* AGI 547Eh */
    pic_shown = 1;
    text_status_update();                                   /* AGI 34BDh */
    text_input_redraw();                                    /* AGI 38D7h */
}

/* ---- new room (AGI 1792h) ---- */

static void new_room(int n)
{
    sound_stop();                                           /* AGI 516Ch */
    objs_forget();                                          /* AGI 1485h */
    keys_flush();                                           /* AGI 4482h */
    script_reset();                                         /* AGI 6FB5h */
    script_recording(1);                                    /* AGI 6FA6h */
    for (int i = 0; i < G.nobjs; i++) {
        agi_obj *o = &G.obj[i];
        o->flags &= ~(OF_ANIMATED | OF_DRAWN);
        o->flags |= OF_UPDATE;
        o->cel_ofs = 0;
        o->view_ofs = 0;
        o->blit = 0;
        o->step_time = o->step_count = o->cycle_count = o->cycle_time = o->step_size = 1;
    }
    resources_forget();                                     /* AGI 10D0h */
    G.player_control = 1;
    G.block_on = 0;
    G.horizon = 36;
    G.var[V_PREV_ROOM] = G.var[V_ROOM];
    G.var[V_ROOM] = (uint8_t)n;
    G.var[V_OBJ_EDGE] = 0;
    G.var[V_OBJ_TOUCH] = 0;
    G.var[V_EGO_VIEW] = G.obj[0].view;
    logic_load(n);
    if (G.trace_logic) logic_load_unrecorded(G.trace_logic);         /* AGI 182Bh */
    switch (G.var[V_EGO_EDGE]) {
    case 1: G.obj[0].y = PIC_H - 1; break;
    case 2: G.obj[0].x = 0; break;
    case 3: G.obj[0].y = 37; break;
    case 4: G.obj[0].x = (int16_t)(PIC_W - G.obj[0].xsize); break;
    }
    G.var[V_EGO_EDGE] = 0;
    flag_set(F_NEW_ROOM);
    memset(G.controller, 0, sizeof G.controller);           /* AGI 4C23h */
    text_status_update();
    text_input_redraw();
}

static void set_string(int s, const char *src)              /* AGI 4D21h, n = 40 */
{
    if (s >= 24) { agi_fail("string %d is out of range", s); return; }
    snprintf(G.strings[s], 40, "%s", src ? src : "");
}

static const char *msg(int n)
{
    const char *m = logic_msg(n);
    return m ? m : "";
}

/* show.obj (AGI 5E13h): the view's first cel at the bottom middle of the
 * picture with its description in a message box, then put back. */
static void show_obj(int n)
{
    static uint8_t saved[PIC_W * PIC_H];
    int was_loaded = view_loaded[n & 255];
    agi_obj o;
    script_recording(0);                                    /* AGI 5E1Bh */
    if (!view_load(n)) {
        script_recording(1);
        return;                         /* ("Not now." was for running out of memory) */
    }
    memset(&o, 0, sizeof o);
    obj_set_view(&o, n);
    o.x = (int16_t)((159 - o.xsize) / 2);
    o.y = 167;
    o.priority = 15;
    o.flags |= OF_FIXED_PRI;
    o.num = 255;
    memcpy(saved, G.pic, sizeof saved);                      /* AGI 9CF0h saves what is under it */
    obj_draw_cel(&o);
    const char *d = views[n & 255].description;
    text_print(d ? d : "", -1, -1, -1);
    memcpy(G.pic, saved, sizeof saved);                      /* AGI 9CF3h */
    if (!was_loaded) view_discard(n);
    script_recording(1);                                    /* AGI 5F5Ch */
}

/* restart.game (AGI 2472h). Returns 1 if the game started again. */
static int restart_game(void)
{
    sound_stop();                                           /* AGI 516Ch */
    int go = flag_isset(16) ? 1 : text_print((const char *)G.ds + 0x0AD3, -1, -1, -1);
    if (!go) return 0;
    input_cancel();                                         /* AGI 3726h */
    int sound = flag_isset(F_SOUND);
    objs_forget();                                          /* AGI 1485h */
    agi_reset();                                            /* AGI 0FA5h */
    flag_set(F_RESTART);
    if (sound) flag_set(F_SOUND);
    G.ticks = 0;
    if (G.trace_logic) logic_load_unrecorded(G.trace_logic);         /* AGI 24E7h */
    menu_enable_all();                                      /* AGI 9247h */
    return 1;
}

static const uint8_t *unsupported(int op, const uint8_t *p)
{
    agi_fail("%s isn't done yet", cmd_name(op));
    return p;
}

const uint8_t *cmd_run(int op, const uint8_t *p)
{
    uint8_t *v = G.var;
    switch (op) {
    case 0x00: return p;
    case 0x01: if (v[p[0]] != 0xFF) v[p[0]]++; return p + 1;          /* AGI 728Eh */
    case 0x02: if (v[p[0]] != 0) v[p[0]]--; return p + 1;             /* AGI 72A1h */
    case 0x03: v[p[0]] = p[1]; return p + 2;
    case 0x04: v[p[0]] = v[p[1]]; return p + 2;
    case 0x05: v[p[0]] += p[1]; return p + 2;
    case 0x06: v[p[0]] += v[p[1]]; return p + 2;
    case 0x07: v[p[0]] -= p[1]; return p + 2;
    case 0x08: v[p[0]] -= v[p[1]]; return p + 2;
    case 0x09: v[v[p[0]]] = v[p[1]]; return p + 2;                    /* lindirectv */
    case 0x0A: v[p[0]] = v[v[p[1]]]; return p + 2;                    /* rindirect */
    case 0x0B: v[v[p[0]]] = p[1]; return p + 2;                       /* lindirectn */
    case 0x0C: flag_set(p[0]); return p + 1;
    case 0x0D: flag_reset(p[0]); return p + 1;
    case 0x0E: flag_toggle(p[0]); return p + 1;
    case 0x0F: flag_set(v[p[0]]); return p + 1;
    case 0x10: flag_reset(v[p[0]]); return p + 1;
    case 0x11: flag_toggle(v[p[0]]); return p + 1;
    case 0x12: new_room(p[0]); return NULL;                           /* AGI 175Ch */
    case 0x13: new_room(v[p[0]]); return NULL;
    case 0x14: logic_load(p[0]); return p + 1;                        /* AGI 113Dh */
    case 0x15: logic_load(v[p[0]]); return p + 1;
    case 0x16: return logic_call(p[0]) ? p + 1 : NULL;                /* AGI 125Ah */
    case 0x17: return logic_call(v[p[0]]) ? p + 1 : NULL;
    case 0x18: pic_load(v[p[0]]); return p + 1;                       /* AGI 4A16h */
    case 0x19: pic_draw(v[p[0]], 0); return p + 1;                    /* AGI 4AAAh */
    case 0x1A:                                                        /* show.pic AGI 4B82h */
        flag_reset(F_NO_CLOSE);
        text_close_window();
        text_picture_shown();
        pic_shown = 1;
        return p;
    case 0x1B:                                                        /* discard.pic AGI 4BAAh */
        if (!pic_loaded[v[p[0]]]) { agi_fail("discard.pic: picture %d isn't loaded", v[p[0]]); return p; }
        script_add(6, v[p[0]]);                                       /* AGI 4BF3h */
        objs_erase_all();
        pic_loaded[v[p[0]]] = 0;
        objs_draw_all();
        return p + 1;
    case 0x1C: pic_draw(v[p[0]], 1); return p + 1;                    /* overlay.pic */
    case 0x1D:                                                        /* show.pri.screen AGI 7254h */
        G.show_priority = 1;
        /* Hercules: AGI 547Eh redoes the dot patterns only here, with
         * DS:174B set (from the priorities, then the colours again) */
        herc_convert();                                               /* AGI 725Fh */
        key_wait_enter_esc();
        G.show_priority = 0;
        herc_convert();                                               /* AGI 7265h */
        return p;
    case 0x1E: view_load(p[0]); return p + 1;
    case 0x1F: view_load(v[p[0]]); return p + 1;
    case 0x20: view_discard(p[0]); return p + 1;
    case 0x21: obj_animate(p[0]); return p + 1;
    case 0x22: objs_unanimate_all(); return p;
    case 0x23:                                                        /* draw AGI 0A06h */
        if (p[0] >= G.nobjs) { agi_fail("draw: object %d is out of range", p[0]); return p; }
        obj_draw(&G.obj[p[0]]);
        return p + 1;
    case 0x24:
        if (p[0] >= G.nobjs) { agi_fail("erase: object %d is out of range", p[0]); return p; }
        obj_erase(&G.obj[p[0]]);
        return p + 1;
    case 0x25: { agi_obj *o = O(p[0]); o->x = o->prev_x = p[1]; o->y = o->prev_y = p[2]; return p + 3; }
    case 0x26: { agi_obj *o = O(p[0]); o->x = o->prev_x = v[p[1]]; o->y = o->prev_y = v[p[2]]; return p + 3; }
    case 0x27: { agi_obj *o = O(p[0]); v[p[1]] = (uint8_t)o->x; v[p[2]] = (uint8_t)o->y; return p + 3; }
    case 0x28: {                                                      /* reposition AGI 7C20h */
        agi_obj *o = O(p[0]);
        o->flags |= OF_REPOSITIONED;
        reposition_axis(&o->x, (int8_t)v[p[1]]);
        reposition_axis(&o->y, (int8_t)v[p[2]]);
        obj_fix_position(o);
        return p + 3;
    }
    case 0x29: obj_set_view(O(p[0]), p[1]); return p + 2;
    case 0x2A: obj_set_view(O(p[0]), v[p[1]]); return p + 2;
    case 0x2B: obj_set_loop(O(p[0]), p[1]); return p + 2;
    case 0x2C: obj_set_loop(O(p[0]), v[p[1]]); return p + 2;
    case 0x2D: O(p[0])->flags |= OF_FIX_LOOP; return p + 1;
    case 0x2E: O(p[0])->flags &= ~OF_FIX_LOOP; return p + 1;
    case 0x2F: { agi_obj *o = O(p[0]); obj_set_cel(o, p[1]); o->flags &= ~OF_NO_ADVANCE; return p + 2; }
    case 0x30: { agi_obj *o = O(p[0]); obj_set_cel(o, v[p[1]]); o->flags &= ~OF_NO_ADVANCE; return p + 2; }
    case 0x31: { agi_obj *o = O(p[0]); v[p[1]] = (uint8_t)(views[o->view].loop[o->loop].ncels - 1); return p + 2; }
    case 0x32: v[p[1]] = O(p[0])->cel; return p + 2;
    case 0x33: v[p[1]] = O(p[0])->loop; return p + 2;
    case 0x34: v[p[1]] = O(p[0])->view; return p + 2;
    case 0x35: v[p[1]] = O(p[0])->loop_count; return p + 2;
    case 0x36: { agi_obj *o = O(p[0]); o->flags |= OF_FIXED_PRI; o->priority = p[1]; return p + 2; }
    case 0x37: { agi_obj *o = O(p[0]); o->flags |= OF_FIXED_PRI; o->priority = v[p[1]]; return p + 2; }
    case 0x38: O(p[0])->flags &= ~OF_FIXED_PRI; return p + 1;
    case 0x39: v[p[1]] = O(p[0])->priority; return p + 2;
    case 0x3A: obj_stop_update(O(p[0])); return p + 1;
    case 0x3B: obj_start_update(O(p[0])); return p + 1;
    case 0x3C:                                                        /* force.update AGI 6A51h */
        O(p[0]);
        objs_erase_all();
        objs_draw_all();
        objs_note_moves_all();
        return p + 1;
    case 0x3D: O(p[0])->flags |= OF_IGNORE_HORIZ; return p + 1;
    case 0x3E: O(p[0])->flags &= ~OF_IGNORE_HORIZ; return p + 1;
    case 0x3F: G.horizon = p[0]; return p + 1;
    case 0x40: O(p[0])->flags |= OF_WATER_ONLY; return p + 1;
    case 0x41: O(p[0])->flags |= OF_LAND_ONLY; return p + 1;
    case 0x42: O(p[0])->flags &= ~(OF_WATER_ONLY | OF_LAND_ONLY); return p + 1;
    case 0x43: O(p[0])->flags |= OF_IGNORE_OBJS; return p + 1;
    case 0x44: O(p[0])->flags &= ~OF_IGNORE_OBJS; return p + 1;
    case 0x45: {                                                      /* distance AGI 47EFh */
        agi_obj *a = O(p[0]), *b = O(p[1]);
        if (!(a->flags & OF_DRAWN) || !(b->flags & OF_DRAWN)) { v[p[2]] = 0xFF; return p + 3; }
        int dy = a->y - b->y, dx = (a->x + a->xsize / 2) - (b->x + b->xsize / 2);
        unsigned d = (unsigned)((dy < 0 ? -dy : dy) + (dx < 0 ? -dx : dx));
        v[p[2]] = (uint8_t)(d > 0xFE ? 0xFE : d);
        return p + 3;
    }
    case 0x46: O(p[0])->flags &= ~OF_CYCLING; return p + 1;
    case 0x47: O(p[0])->flags |= OF_CYCLING; return p + 1;
    case 0x48: { agi_obj *o = O(p[0]); o->cycle = 0; o->flags |= OF_CYCLING; return p + 1; }
    case 0x49: { agi_obj *o = O(p[0]); o->cycle = 1; o->flags |= OF_CYCLING | OF_UPDATE | OF_NO_ADVANCE; o->parm[0] = p[1]; flag_reset(p[1]); return p + 2; }
    case 0x4A: { agi_obj *o = O(p[0]); o->cycle = 3; o->flags |= OF_CYCLING; return p + 1; }
    case 0x4B: { agi_obj *o = O(p[0]); o->cycle = 2; o->flags |= OF_CYCLING | OF_UPDATE | OF_NO_ADVANCE; o->parm[0] = p[1]; flag_reset(p[1]); return p + 2; }
    case 0x4C: { agi_obj *o = O(p[0]); o->cycle_time = o->cycle_count = v[p[1]]; return p + 2; }
    case 0x4D: {                                                      /* stop.motion AGI 6E01h */
        agi_obj *o = O(p[0]);
        o->dir = 0; o->motion = 0;
        if (is_ego(o)) { v[V_EGO_DIR] = 0; G.player_control = 0; }
        return p + 1;
    }
    case 0x4E: {                                                      /* start.motion AGI 6E3Eh */
        agi_obj *o = O(p[0]);
        o->motion = 0;
        if (is_ego(o)) { v[V_EGO_DIR] = 0; G.player_control = 1; }
        return p + 1;
    }
    case 0x4F: O(p[0])->step_size = v[p[1]]; return p + 2;
    case 0x50: { agi_obj *o = O(p[0]); o->step_count = o->step_time = v[p[1]]; return p + 2; }
    case 0x51: case 0x52: {                                           /* move.obj(.v) AGI 6C1Dh */
        agi_obj *o = O(p[0]);
        int x = p[1], y = p[2], s = p[3];
        if (op == 0x52) { x = v[x]; y = v[y]; s = v[s]; }
        o->motion = 3;
        o->parm[0] = (uint8_t)x;
        o->parm[1] = (uint8_t)y;
        o->parm[2] = o->step_size;
        if (s) o->step_size = (uint8_t)s;
        o->parm[3] = p[4];
        flag_reset(p[4]);
        o->flags |= OF_UPDATE;
        if (is_ego(o)) G.player_control = 0;
        obj_motion_move(o);
        return p + 5;
    }
    case 0x53: {                                                      /* follow.ego AGI 6D3Bh */
        agi_obj *o = O(p[0]);
        o->motion = 2;
        o->parm[0] = p[1] > o->step_size ? p[1] : o->step_size;
        o->parm[1] = p[2];
        flag_reset(p[2]);
        o->parm[2] = 0xFF;
        o->flags |= OF_UPDATE;
        return p + 3;
    }
    case 0x54: {                                                      /* wander AGI 6DA1h */
        agi_obj *o = O(p[0]);
        if (is_ego(o)) G.player_control = 0;
        o->motion = 1;
        o->flags |= OF_UPDATE;
        return p + 1;
    }
    case 0x55: O(p[0])->motion = 0; return p + 1;
    case 0x56: O(p[0])->dir = v[p[1]]; return p + 2;
    case 0x57: v[p[1]] = O(p[0])->dir; return p + 2;
    case 0x58: O(p[0])->flags |= OF_IGNORE_BLOCK; return p + 1;
    case 0x59: O(p[0])->flags &= ~OF_IGNORE_BLOCK; return p + 1;
    case 0x5A: G.block_on = 1; G.block[0] = p[0]; G.block[1] = p[1]; G.block[2] = p[2]; G.block[3] = p[3]; return p + 4;
    case 0x5B: G.block_on = 0; return p;
    case 0x5C: G.item_room[item_arg(p[0])] = 0xFF; return p + 1;      /* get */
    case 0x5D: G.item_room[item_arg(v[p[0]])] = 0xFF; return p + 1;   /* get.v */
    case 0x5E: G.item_room[item_arg(p[0])] = 0; return p + 1;         /* drop */
    case 0x5F: G.item_room[item_arg(p[0])] = v[p[1]]; return p + 2;   /* put */
    case 0x60: G.item_room[item_arg(v[p[0]])] = v[p[1]]; return p + 2;/* put.v */
    case 0x61: v[p[1]] = G.item_room[item_arg(v[p[0]])]; return p + 2;/* get.room.v */
    case 0x62: sound_load(p[0]); return p + 1;
    case 0x63: sound_start(p[0], p[1]); return p + 2;
    case 0x64: sound_stop(); return p;
    case 0x65: text_print(msg(p[0]), -1, -1, -1); return p + 1;
    case 0x66: text_print(msg(v[p[0]]), -1, -1, -1); return p + 1;
    case 0x67: text_display(p[0], p[1], msg(p[2])); return p + 3;
    case 0x68: text_display(v[p[0]], v[p[1]], msg(v[p[2]])); return p + 3;
    case 0x69: text_clear_lines(p[0], p[1], p[2]); return p + 3;
    case 0x6A: text_mode(1); return p;                                /* text.screen */
    case 0x6B: text_mode(0); return p;                                /* graphics */
    case 0x6C: text_set_cursor_char(msg(p[0])[0]); return p + 1;
    case 0x6D: text_set_attr(p[0], p[1]); return p + 2;
    case 0x6E: G.shake = p[0]; return p + 1;                          /* display only */
    case 0x6F: text_configure(p[0], p[1], p[2]); return p + 3;
    case 0x70: text_status_line(1); return p;
    case 0x71: text_status_line(0); return p;
    case 0x72: set_string(p[0], msg(p[1])); return p + 2;
    case 0x73: {                                                      /* get.string AGI 0C44h */
        int s = p[0], max = p[4] + 1;
        if (max > 40) max = 40;
        if (s >= 24) { agi_fail("string %d is out of range", s); return p + 5; }
        G.strings[s][0] = 0;
        if (text_herc_box_wanted())                                   /* AGI 0CB9h */
            text_box_edit(msg(p[1]), G.strings[s], max);
        else
            text_get_line(G.strings[s], max, p[2] < 25 ? p[2] : -1, p[3], msg(p[1]));
        return p + 5;
    }
    case 0x74:                                                        /* word.to.string AGI 0D70h */
        set_string(p[0], p[1] < 10 ? parse_word_at[p[1]] : NULL);
        return p + 2;
    case 0x75: parse_line(G.strings[p[0] % 24]); return p + 1;        /* AGI 1958h */
    case 0x76: {                                                      /* get.num AGI 7126h */
        char buf[4] = "";
        if (text_herc_box_wanted())                                   /* AGI 7136h */
            text_box_edit(msg(p[0]), buf, 4);
        else
            text_get_line(buf, 4, -2, 0, msg(p[0]));
        const char *s = buf;
        int n = 0;                                                    /* AGI 4DC6h */
        while (*s == ' ') s++;
        while (*s >= '0' && *s <= '9') n = n * 10 + (*s++ - '0');
        v[p[1]] = (uint8_t)n;
        return p + 2;
    }
    case 0x77: G.input_enabled = 0; text_input_enable(0); return p;
    case 0x78: G.input_enabled = 1; text_input_enable(1); return p;
    case 0x79: {                                                      /* set.key AGI 4C3Dh */
        for (int i = 0; i < 39; i++)
            if (G.key_map[i][0] == 0) {
                G.key_map[i][0] = (uint16_t)(p[0] | (p[1] << 8));
                G.key_map[i][1] = p[2];
                break;
            }
        return p + 3;
    }
    case 0x7A: add_to_pic(p[0], p[1], p[2], p[3], p[4], p[5] | (p[6] << 4)); return p + 7;
    case 0x7B: add_to_pic(v[p[0]], v[p[1]], v[p[2]], v[p[3]], v[p[4]], v[p[5]] | (v[p[6]] << 4)); return p + 7;
    case 0x7F: return p;                                              /* init.disk */
    case 0x82: {                                                      /* random AGI 4F42h */
        unsigned range = (unsigned)(p[1] - p[0] + 1) & 0xFFFF;
        v[p[2]] = (uint8_t)(agi_random() % range + p[0]);
        return p + 3;
    }
    case 0x83: G.player_control = 0; return p;                        /* AGI 6F68h */
    case 0x84: G.player_control = 1; G.obj[0].motion = 0; return p;   /* AGI 6F7Ah */
    case 0x86:                                                        /* quit AGI 027Fh */
        sound_stop();
        if (p[0] == 1 || text_print((const char *)G.ds + 0x05E3, -1, -1, -1) == 1)
            G.quit = 1;
        return G.quit ? NULL : p + 1;
    case 0x88:                                                        /* pause AGI 0257h */
        G.clock_paused = 1;
        keys_flush();
        sound_stop();
        text_print((const char *)G.ds + 0x0C05, -1, -1, -1);
        G.clock_paused = 0;
        return p;
    case 0x89: input_echo(); return p;
    case 0x8A: input_cancel(); return p;
    case 0x8B: return p;                                              /* init.joy: no joystick */
    case 0x8C: toggle_monitor(); return p;                            /* AGI 7885h */
    case 0x8D:                                                        /* version AGI 7275h */
        text_print((const char *)G.ds + 0x0AA3, -1, -1, -1);
        /* Remake addition: one more credit after the interpreter's (LSL1
         * shows these with Alt+V and when debug mode goes on). The host
         * turns it on; lslrun leaves it off so lockstep is unaffected. */
        if (G.extra_credit && !G.error[0] && !G.quit)
            text_print("Desktop SDL3 remake\n     Dec 2026\n\n  Claude Opus 5.5", -1, -1, -1);
        return p;
    case 0x8E: script_set_size(p[0]); return p + 1;                   /* AGI 70A3h */
    case 0x8F: game_id_set(msg(p[0])); return p + 1;                  /* set.game.id AGI 0E7Eh */
    case 0x90: return p + 1;                                          /* log: writes LOGFILE; not kept */
    case 0x91: G.cur->scan = p; return p;                             /* AGI 1335h */
    case 0x92: G.cur->scan = G.cur->code; return p;                   /* AGI 134Ah */
    case 0x93: case 0x94: {                                           /* reposition.to(.v) AGI 7CB0h */
        agi_obj *o = O(p[0]);
        o->x = op == 0x93 ? p[1] : v[p[1]];
        o->y = op == 0x93 ? p[2] : v[p[2]];
        o->flags |= OF_REPOSITIONED;
        obj_fix_position(o);
        return p + 3;
    }
    case 0x95: return trace_on(p);                                    /* trace.on, AGI 8BCAh */
    case 0x96:                                                        /* trace.info AGI 8C76h */
        G.trace_logic = p[0];
        G.trace_top = p[1];
        G.trace_height = p[2] < 2 ? 2 : p[2];
        return p + 3;
    case 0x97: text_print(msg(p[0]), p[1], p[2], p[3] ? p[3] : 30); return p + 4;
    case 0x98: text_print(msg(v[p[0]]), v[p[1]], v[p[2]], v[p[3]] ? v[p[3]] : 30); return p + 4;
    case 0x99: view_discard(v[p[0]]); return p + 1;
    case 0x9A: text_clear_rect(p[0], p[1], p[2], p[3], p[4]); return p + 5;
    case 0x9B: return p + 2;                                          /* set.upper.left */
    case 0x9C: menu_add(msg(p[0])); return p + 1;
    case 0x9D: menu_add_item(msg(p[0]), p[1]); return p + 2;
    case 0x9E: menu_submit(); return p;
    case 0x9F: menu_enable(p[0], 1); return p + 1;
    case 0xA0: menu_enable(p[0], 0); return p + 1;
    case 0xA1: menu_request(); return p;
    case 0x7C: text_inventory(); return p;
    case 0x80: return restart_game() ? NULL : p;                            /* status AGI 31D8h */
    case 0x81: show_obj(p[0]); return p + 1;                          /* AGI 5DF7h */
    case 0xA2: show_obj(v[p[0]]); return p + 1;                       /* show.obj.v AGI 5DD3h */
    case 0xA5: v[p[0]] = (uint8_t)(v[p[0]] * p[1]); return p + 2;
    case 0xA6: v[p[0]] = (uint8_t)(v[p[0]] * v[p[1]]); return p + 2;
    case 0xA7:
        if (!p[1]) { agi_fail("div.n by 0"); return p; }
        v[p[0]] = (uint8_t)(v[p[0]] / p[1]); return p + 2;
    case 0xA8:
        if (!v[p[1]]) { agi_fail("div.v by 0"); return p; }
        v[p[0]] = (uint8_t)(v[p[0]] / v[p[1]]); return p + 2;
    case 0xA9: text_close_window(); return p;
    case 0xAB: script_push(); return p;                               /* AGI 70C4h */
    case 0xAC: script_pop(); return p;                                /* AGI 70D6h */
    case 0x7D: save_game(); return p;                                 /* AGI 2753h */
    case 0x7E: return restore_game() ? NULL : p;                      /* AGI 2512h */
    default: break;
    }
    return unsupported(op, p);
}
