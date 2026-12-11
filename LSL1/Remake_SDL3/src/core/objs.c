/* objs.c - animated objects ("screen objects"): a port of the AGI v2.917
 * code that sets views, loops and cels, moves objects, checks where they may
 * stand, and draws them into the picture buffer with their backgrounds saved.
 * The original routine for each part is named (AGI xxxxh) beside it.
 */
#include <stdlib.h>
#include <string.h>
#include "agi.h"
#include "objs.h"
#include "herc.h"
#include "save.h"

/* Priority for each row of the picture (DS:1270, built at AGI 55DAh):
 * rows 0-47 are priority 4, then 12 rows each for 5..14. */
static uint8_t pri_table[PIC_H];

void objs_init(void)
{
    int y = 0;
    for (; y < 48; y++) pri_table[y] = 4;
    for (int p = 5; p <= 14; p++)
        for (int i = 0; i < 12; i++) pri_table[y++] = (uint8_t)p;
}

int priority_of_row(int y) { return pri_table[(uint8_t)y % PIC_H]; }

/* Row used to sort an object with a fixed priority (AGI 4CBBh). */
static int row_of_priority(int p) { return (p - 5) * 12 + 48; }

/* ---- views ---- */

agi_view views[256];
uint8_t view_loaded[256];

/* CGA_GRAF 0037h (called at AGI 5857h when a view loads on CGA): turn the
 * colours of every cel into CGA codes, through the view table (DS:1D5C
 * composite, DS:1D6C RGB). On RGB the table is a fresh copy for each view,
 * and each cel's transparent colour is marked 44h in it, which then stays
 * for the later cels of the view. Loops that share cels (the same offset
 * as the loop before) aren't done twice. */
static void view_to_cga(uint8_t *v, size_t len)
{
    uint8_t tbl[16];
    int rgb = G.display_type == 1;
    memcpy(tbl, rgb ? G.tables.cga_view_rgb : G.tables.cga_view_comp, 16);
    if (len < 5) return;
    int nloops = v[2], last = 0;
    for (int l = 0; l < nloops; l++) {
        size_t lp = 5 + 2 * (size_t)l;
        if (lp + 1 >= len) return;
        int lofs = v[lp] | (v[lp + 1] << 8);
        if (lofs == last) continue;
        last = lofs;
        if ((size_t)lofs >= len) return;
        int ncels = v[lofs];
        for (int c = 0; c < ncels; c++) {
            size_t cp = (size_t)lofs + 1 + 2 * (size_t)c;
            if (cp + 1 >= len) return;
            size_t cel = (size_t)lofs + (size_t)(v[cp] | (v[cp + 1] << 8));
            if (cel + 2 >= len) return;
            int rows = v[cel + 1];
            int key = v[cel + 2] & 0x0F, mirror = v[cel + 2] & 0xF0;
            if (rgb) tbl[key] = 0x44;
            v[cel + 2] = (uint8_t)((tbl[key] & 0x0F) | mirror);
            size_t p = cel + 3;
            while (rows > 0 && p < len) {
                uint8_t b = v[p];
                if (b == 0) { p++; rows--; continue; }
                v[p++] = (uint8_t)((tbl[b >> 4] & 0xF0) | (b & 0x0F));
            }
        }
    }
}

static uint8_t *cga_view[256];      /* the converted copy views[n] points into */

int view_load(int n)                                        /* AGI 3979h/39B1h */
{
    size_t len;
    const uint8_t *d;
    n &= 255;
    if (view_loaded[n])
        return 1;
    script_add(1, n);                                       /* AGI 3A1Eh */
    d = game_resource(G.game, RES_VIEW, n, &len);
    if (d && (G.display_type == 0 || G.display_type == 1)) {   /* AGI 5857h (the original: machine 0 only) */
        free(cga_view[n]);
        cga_view[n] = malloc(len);
        if (cga_view[n]) {
            memcpy(cga_view[n], d, len);
            view_to_cga(cga_view[n], len);
            d = cga_view[n];
        }
    }
    if (!d || view_parse(&views[n], d, len) != 0) {
        agi_fail("view %d is missing or damaged", n);
        return 0;
    }
    objs_erase_all();
    view_loaded[n] = 1;
    objs_draw_all();
    return 1;
}

void view_discard(int n)                                    /* AGI 3F0Dh */
{
    n &= 255;
    if (!view_loaded[n]) {
        agi_fail("discard.view: view %d isn't loaded", n);   /* error 1 */
        return;
    }
    script_add(7, n);                                       /* AGI 3F35h */
    objs_erase_all();
    view_loaded[n] = 0;
    objs_draw_all();
}

static const view_cel *cur_cel(const agi_obj *o)
{
    return &views[o->view].loop[o->loop].cel[o->cel];
}

static int obj_index(const agi_obj *o) { return (int)(o - G.obj); }

/* AGI 3D6Ah: point at cel n and take its size. */
static void cel_point(agi_obj *o, int n)
{
    o->cel = (uint8_t)n;
    o->cel_ofs = cur_cel(o)->offset;
    o->xsize = cur_cel(o)->w;
    o->ysize = cur_cel(o)->h;
}

void obj_set_cel(agi_obj *o, int n)                         /* AGI 3CCBh */
{
    if (!o->view_ofs) { agi_fail("set.cel: object %d has no view", obj_index(o)); return; }  /* error 0Ah */
    if (n >= o->cel_count) { agi_fail("set.cel: object %d has no cel %d", obj_index(o), n); return; } /* error 8 */
    cel_point(o, n);
    if (o->x + o->xsize > PIC_W) {
        o->flags |= OF_REPOSITIONED;
        o->x = (int16_t)(PIC_W - o->xsize);
    }
    if (o->y - o->ysize < -1) {
        o->flags |= OF_REPOSITIONED;
        o->y = (int16_t)(o->ysize - 1);
        if (o->y <= G.horizon && !(o->flags & OF_IGNORE_HORIZ))
            o->y = (int16_t)(G.horizon + 1);
    }
}

/* AGI 3C1Bh: point at loop n; the cel goes back to 0 if it doesn't exist. */
static void loop_point(agi_obj *o, int n)
{
    o->loop = (uint8_t)n;
    o->loop_ofs = n + 1;
    o->cel_count = (uint8_t)views[o->view].loop[n].ncels;
    if (o->cel >= o->cel_count)
        o->cel = 0;
}

void obj_set_loop(agi_obj *o, int n)                        /* AGI 3BB7h */
{
    if (!o->view_ofs) { agi_fail("set.loop: object %d has no view", obj_index(o)); return; } /* error 6 */
    if (n >= o->loop_count) { agi_fail("set.loop: object %d has no loop %d", obj_index(o), n); return; } /* error 5 */
    loop_point(o, n);
    obj_set_cel(o, o->cel);
}

void obj_set_view(agi_obj *o, int n)                        /* AGI 3AE7h */
{
    n &= 255;
    if (!view_loaded[n]) { agi_fail("set.view: view %d isn't loaded", n); return; } /* error 3 */
    o->view_ofs = n + 1;
    o->view = (uint8_t)n;
    o->loop_count = (uint8_t)views[n].nloops;
    obj_set_loop(o, o->loop < o->loop_count ? o->loop : 0);
}

/* ---- where an object may be ---- */

/* AGI 594Ch: inside the picture and below the horizon? */
static int pos_ok(const agi_obj *o)
{
    return o->x >= 0 && o->x + o->xsize <= PIC_W && o->y - o->ysize >= -1 &&
           o->y <= PIC_H - 1 &&
           ((o->flags & OF_IGNORE_HORIZ) || o->y > G.horizon);
}

/* AGI 4719h: does it bump into another object? */
static int collides(const agi_obj *o)
{
    if (o->flags & OF_IGNORE_OBJS)
        return 0;
    for (int i = 0; i < G.nobjs; i++) {
        const agi_obj *d = &G.obj[i];
        if ((d->flags & (OF_ANIMATED | OF_DRAWN)) != (OF_ANIMATED | OF_DRAWN)) continue;
        if (d->flags & OF_IGNORE_OBJS) continue;
        if (o->num == d->num) continue;
        if (o->x + o->xsize < d->x || o->x > d->x + d->xsize) continue;
        if (o->y == d->y) return 1;
        if (o->y > d->y && o->prev_y < d->prev_y) return 1;
        if (o->y < d->y && o->prev_y > d->prev_y) return 1;
    }
    return 0;
}

/* AGI 55F0h: may the object stand here? Looks at the priority of the
 * picture under its bottom row. Sets f0 (water) and f3 (trigger) for ego. */
static int can_be_here(agi_obj *o)
{
    int ok = 1, all_water = 1, trigger = 0;
    if (!(o->flags & OF_FIXED_PRI))
        o->priority = pri_table[(uint8_t)o->y % PIC_H];
    if (o->priority == 15) {
        all_water = 0;      /* bx is 0 here in the original */
    } else {
        const uint8_t *p = G.pic + (uint8_t)o->y * PIC_W + (uint8_t)o->x;
        int w = cur_cel(o)->w;
        for (int i = 0; i < w; i++) {
            int c = p[i] & 0xF0;
            if (c == 0x00) { ok = 0; break; }
            if (c == 0x30) continue;
            all_water = 0;
            if (c == 0x10 && !(o->flags & OF_IGNORE_BLOCK)) { ok = 0; break; }
            if (c == 0x20) trigger = 1;
        }
        if (ok) {
            if (all_water) { if (o->flags & OF_LAND_ONLY) ok = 0; }
            else if (o->flags & OF_WATER_ONLY) ok = 0;
        }
    }
    if (o->num == 0) {
        if (trigger) flag_set(F_EGO_TRIGGER); else flag_reset(F_EGO_TRIGGER);
        if (all_water) flag_set(F_EGO_WATER); else flag_reset(F_EGO_WATER);
    }
    return ok;
}

/* AGI 5872h: move the object to the nearest place it may be, searching
 * in a growing square spiral (left, down, right, up). */
void obj_fix_position(agi_obj *o)
{
    int dir = 0, count = 1, len = 1;
    if (o->y <= G.horizon && !(o->flags & OF_IGNORE_HORIZ))
        o->y = (int16_t)(G.horizon + 1);
    for (int guard = 0; guard < 200000; guard++) {
        if (pos_ok(o) && !collides(o) && can_be_here(o))
            return;
        switch (dir) {
        case 0: o->x--; if (--count == 0) { dir = 1; count = len; } break;
        case 1: o->y++; if (--count == 0) { dir = 2; count = ++len; } break;
        case 2: o->x++; if (--count == 0) { dir = 3; count = len; } break;
        case 3: o->y--; if (--count == 0) { dir = 0; count = ++len; } break;
        }
    }
}

/* ---- drawing: the two lists of drawn objects and their saved backgrounds ---- */

typedef struct {
    agi_obj *o;
    int x, y, w, h;
    uint8_t *save;
} blit;

typedef struct {
    blit b[AGI_MAX_OBJS];
    int n;          /* b[0] is the tail (drawn first), b[n-1] the head */
} blit_list;

static blit_list upd_list;      /* DS:16F5: animated, drawn, updating */
static blit_list stat_list;     /* DS:16F9: animated, drawn, not updating */

static int is_update(const agi_obj *o) { return (o->flags & 0x51) == 0x51; }  /* AGI 691Dh */
static int is_static(const agi_obj *o) { return (o->flags & 0x51) == 0x41; }  /* AGI 693Eh */

/* AGI 0358h: collect the objects, nearest the top first. */
static void list_build(blit_list *l, int (*pred)(const agi_obj *))
{
    agi_obj *sel[AGI_MAX_OBJS];
    int key[AGI_MAX_OBJS], n = 0;
    for (int i = 0; i < G.nobjs; i++) {
        agi_obj *o = &G.obj[i];
        if (!pred(o)) continue;
        sel[n] = o;
        key[n] = (o->flags & OF_FIXED_PRI) ? row_of_priority(o->priority) : o->y;
        n++;
    }
    l->n = 0;
    for (int k = 0; k < n; k++) {
        int best = 0, bk = 0xFF;
        for (int i = 0; i < n; i++)
            if (key[i] < bk) { bk = key[i]; best = i; }
        key[best] = 0xFF;
        /* AGI 042Fh: a node with the object's current place and size */
        blit *b = &l->b[l->n++];
        agi_obj *o = sel[best];
        b->o = o;
        b->x = o->x;
        b->y = o->y - o->ysize + 1;
        b->w = o->xsize;
        b->h = o->ysize;
        b->save = malloc((size_t)(b->w > 0 ? b->w : 1) * (size_t)(b->h > 0 ? b->h : 1)
                         + (size_t)herc_save_size(b->x, b->w, b->h));
        o->blit = 1;
    }
}

/* AGI 9CF9h: save the picture under a node. */
static void blit_save(blit *b)
{
    for (int r = 0; r < b->h; r++)
        for (int c = 0; c < b->w; c++) {
            int i = ((uint8_t)(b->y + r)) * PIC_W + (uint8_t)b->x + c;
            b->save[r * b->w + c] = (i >= 0 && i < PIC_W * PIC_H) ? G.pic[i] : 0;
        }
    herc_save(b->save + b->w * b->h, b->x, b->y, b->w, b->h);   /* HGC_OBJS 9CF9h */
}

/* AGI 9D38h: put it back. */
static void blit_restore(blit *b)
{
    for (int r = 0; r < b->h; r++)
        for (int c = 0; c < b->w; c++) {
            int i = ((uint8_t)(b->y + r)) * PIC_W + (uint8_t)b->x + c;
            if (i >= 0 && i < PIC_W * PIC_H)
                G.pic[i] = b->save[r * b->w + c];
        }
    herc_restore(b->save + b->w * b->h, b->x, b->y, b->w, b->h);    /* HGC_OBJS 9D64h */
}

/* AGI 9D75h: draw the object's cel into the picture buffer, behind
 * anything with a higher priority. Control lines (priority 0-2) take the
 * priority of the first real line below them. Sets f1 if ego is hidden. */
void obj_draw_cel(agi_obj *o)
{
    const view_cel *c = cur_cel(o);
    static uint8_t px[256 * 256], runs[256 * 256];
    int hidden = 1;
    view_decode_cel(&views[o->view], o->loop, o->cel, px, runs);
    uint8_t pri = (uint8_t)(o->priority << 4);
    int top = (uint8_t)(o->y - c->h + 1);
    for (int r = 0; r < c->h; r++) {
        int row = (top + r) * PIC_W + (uint8_t)o->x;
        for (int x = 0; x < c->w; x++) {
            uint8_t col = px[r * c->w + x];
            if (col == c->key) continue;
            int i = row + x;
            if (i < 0 || i >= PIC_W * PIC_H) continue;
            uint8_t here = G.pic[i] & 0xF0, put = pri;
            if (here <= 0x20) {
                /* A control line: it stays, with the sprite's colour, if
                 * the first real priority below it isn't in front. */
                uint8_t below = 0;
                for (int j = i; j < 0x6860; ) {
                    j += PIC_W;
                    below = G.pic[j] & 0xF0;
                    if (below > 0x20) break;
                }
                if (below > pri) continue;
                put = here;
            } else if (here > pri) {
                continue;
            }
            G.pic[i] = put | col;
            /* Hercules: the dot pattern too; the row phase counts down
             * from the cel height (HGC_OBJS 9DF3h) */
            herc_sprite_pixel((uint8_t)o->x + x, top + r, col, runs[r * c->w + x], c->h - r);
            hidden = 0;
        }
    }
    if (o->num == 0) {
        if (hidden) flag_set(F_EGO_HIDDEN); else flag_reset(F_EGO_HIDDEN);
    }
}

static void list_draw(blit_list *l)                         /* AGI 045Eh */
{
    for (int i = 0; i < l->n; i++) {
        blit_save(&l->b[i]);
        obj_draw_cel(l->b[i].o);
    }
}

static void list_erase(blit_list *l)                        /* AGI 0307h */
{
    for (int i = l->n - 1; i >= 0; i--)
        blit_restore(&l->b[i]);
    for (int i = 0; i < l->n; i++) {                        /* AGI 032Dh */
        free(l->b[i].save);
        l->b[i].o->blit = 0;
    }
    l->n = 0;
}

void objs_forget(void)
{
    for (int i = 0; i < upd_list.n; i++) free(upd_list.b[i].save);
    for (int i = 0; i < stat_list.n; i++) free(stat_list.b[i].save);
    upd_list.n = stat_list.n = 0;
}

/* AGI 0488h: note which objects stopped moving. */
static void list_note_moves(blit_list *l)
{
    for (int i = l->n - 1; i >= 0; i--) {
        agi_obj *o = l->b[i].o;
        o->prev_cel_ofs = o->cel_ofs;                       /* AGI 569Ah */
        if (o->step_count != o->step_time) continue;
        if (o->x == o->prev_x && o->y == o->prev_y) {
            o->flags |= OF_STOPPED;
        } else {
            o->prev_x = o->x;
            o->prev_y = o->y;
            o->flags &= ~OF_STOPPED;
        }
    }
}

void objs_erase_all(void)                                   /* AGI 698Dh */
{
    list_erase(&upd_list);
    list_erase(&stat_list);
}

void objs_draw_all(void)                                    /* AGI 69C7h */
{
    list_build(&stat_list, is_static);
    list_draw(&stat_list);
    list_build(&upd_list, is_update);
    list_draw(&upd_list);
}

void objs_erase_updating(void) { list_erase(&upd_list); }
void objs_draw_updating(void) { list_build(&upd_list, is_update); list_draw(&upd_list); }
void objs_erase_static(void) { list_erase(&stat_list); }
void objs_draw_static(void) { list_build(&stat_list, is_static); list_draw(&stat_list); }

void obj_draw(agi_obj *o)                                   /* AGI 0A06h */
{
    if (!o->cel_ofs) { agi_fail("draw: object %d has no cel", obj_index(o)); return; } /* error 14h */
    if (o->flags & OF_DRAWN) return;
    o->flags |= OF_UPDATE;
    obj_fix_position(o);
    o->prev_cel_ofs = o->cel_ofs;
    o->prev_x = o->x;
    o->prev_y = o->y;
    list_erase(&upd_list);
    o->flags |= OF_DRAWN;
    objs_draw_updating();
    o->prev_cel_ofs = o->cel_ofs;                           /* AGI 569Ah */
    o->flags &= ~OF_NO_ADVANCE;
}

void obj_erase(agi_obj *o)                                  /* AGI 0AABh */
{
    if (!(o->flags & OF_DRAWN)) return;
    list_erase(&upd_list);
    int was_static = !(o->flags & OF_UPDATE);
    if (was_static) list_erase(&stat_list);
    o->flags &= ~OF_DRAWN;
    if (was_static) objs_draw_static();
    objs_draw_updating();
    o->prev_cel_ofs = o->cel_ofs;
}

void obj_stop_update(agi_obj *o)                            /* AGI 6A7Dh */
{
    if (!(o->flags & OF_UPDATE)) return;
    objs_erase_all();
    o->flags &= ~OF_UPDATE;
    objs_draw_all();
}

void obj_start_update(agi_obj *o)                           /* AGI 6A9Bh */
{
    if (o->flags & OF_UPDATE) return;
    objs_erase_all();
    o->flags |= OF_UPDATE;
    objs_draw_all();
}

/* ---- each cycle ---- */

/* AGI 48B3h: the next cel for a cycling object. */
static void obj_advance_cel(agi_obj *o)
{
    if (o->flags & OF_NO_ADVANCE) {
        o->flags &= ~OF_NO_ADVANCE;
        return;
    }
    int cel = o->cel, last = o->cel_count - 1;
    int done = 0;
    switch (o->cycle) {
    case 0:                                         /* normal */
        if (++cel > last) cel = 0;
        break;
    case 1:                                         /* end of loop */
        if (cel >= last || ++cel == last) done = 1;
        break;
    case 2:                                         /* reverse loop */
        if (cel == 0 || --cel == 0) done = 1;
        break;
    case 3:                                         /* reverse */
        if (cel > 0) cel--; else cel = last;
        break;
    }
    if (done) {
        flag_set(o->parm[0]);
        o->flags &= ~OF_CYCLING;
        o->dir = 0;
        o->cycle = 0;
    }
    obj_set_cel(o, cel);
}

/* AGI 16EDh: direction from (x, y) towards (tx, ty), within step. */
int direction_to(int x, int y, int tx, int ty, int step)
{
    int dx = tx - x, dy = ty - y;
    int cx = dx <= -step ? 0 : dx >= step ? 2 : 1;          /* AGI 172Dh */
    int cy = dy <= -step ? 0 : dy >= step ? 2 : 1;
    return ds16(0x0A7D + cy * 6 + cx * 2);
}

/* AGI 16B9h: a move.obj has finished. */
void obj_move_done(agi_obj *o)
{
    o->step_size = o->parm[2];
    flag_set(o->parm[3]);
    o->motion = 0;
    if (o == &G.obj[0]) {
        G.player_control = 1;
        G.var[V_EGO_DIR] = 0;
    }
}

void obj_motion_move(agi_obj *o)                            /* AGI 1672h */
{
    o->dir = (uint8_t)direction_to(o->x, o->y, o->parm[0], o->parm[1], o->step_size);
    if (o == &G.obj[0])
        G.var[V_EGO_DIR] = o->dir;
    if (o->dir == 0)
        obj_move_done(o);
}

static void obj_motion_wander(agi_obj *o)                   /* AGI 3F5Ah */
{
    uint8_t was = o->parm[0]--;
    if (was == 0 || (o->flags & OF_STOPPED)) {
        o->dir = agi_random() % 9;                          /* AGI 3FA3h */
        if (o == &G.obj[0])
            G.var[V_EGO_DIR] = o->dir;
        while (o->parm[0] < 6)
            o->parm[0] = agi_random() % 51;
    }
}

static int iabs(int v) { return v < 0 ? -v : v; }

static void obj_motion_follow(agi_obj *o)                   /* AGI 0B36h */
{
    agi_obj *ego = &G.obj[0];
    int ex = ego->x + ego->xsize / 2;
    int ox = o->x + o->xsize / 2;
    int dir = direction_to(ox, o->y, ex, ego->y, o->parm[0]);
    if (dir == 0) {
        o->dir = 0;
        o->motion = 0;
        flag_set(o->parm[1]);
        return;
    }
    if (o->parm[2] == 0xFF) {
        o->parm[2] = 0;
    } else if (o->flags & OF_STOPPED) {
        do o->dir = agi_random() % 9; while (o->dir == 0);
        unsigned d = (unsigned)((iabs(o->y - ego->y) + iabs(ox - ex)) / 2 + 1);
        if (d <= o->step_size) {
            o->parm[2] = o->step_size;
        } else {
            do o->parm[2] = (uint8_t)(agi_random() % d); while (o->parm[2] < o->step_size);
        }
        return;
    }
    if (o->parm[2] != 0) {
        if ((int8_t)o->parm[2] >= (int8_t)o->step_size) o->parm[2] -= o->step_size;
        else o->parm[2] = 0;
        return;
    }
    o->dir = (uint8_t)dir;
}

/* AGI 7B1Fh: inside the block set by block()? */
static int in_block(int x, int y)
{
    return G.block[0] < x && x < G.block[2] && G.block[1] < y && y < G.block[3];
}

/* AGI 06D9h: stop at the edge of the block. */
static void obj_check_block(agi_obj *o)
{
    int x = o->x, y = o->y, s = o->step_size;
    int was = in_block(x, y);
    switch (o->dir) {
    case 1: y -= s; break;
    case 2: x += s; y -= s; break;
    case 3: x += s; break;
    case 4: x += s; y += s; break;
    case 5: y += s; break;
    case 6: x -= s; y += s; break;
    case 7: x -= s; break;
    case 8: x -= s; y -= s; break;
    }
    if (was == in_block(x, y)) {
        o->flags &= ~OF_BLOCKED;
    } else {
        o->flags |= OF_BLOCKED;
        o->dir = 0;
        if (o == &G.obj[0])
            G.var[V_EGO_DIR] = 0;
    }
}

static void obj_motion(agi_obj *o)                          /* AGI 067Ah */
{
    switch (o->motion) {
    case 1: obj_motion_wander(o); break;
    case 2: obj_motion_follow(o); break;
    case 3: obj_motion_move(o); break;
    }
    if (!G.block_on)
        o->flags &= ~OF_BLOCKED;
    else if (!(o->flags & OF_IGNORE_BLOCK) && o->dir != 0)
        obj_check_block(o);
}

void objs_motion(void)                                      /* AGI 0644h */
{
    for (int i = 0; i < G.nobjs; i++) {
        agi_obj *o = &G.obj[i];
        if (is_update(o) && o->step_count == 1)
            obj_motion(o);
    }
}

/* AGI 150Ah: move every updating object one step. */
static void objs_move(void)
{
    G.var[V_OBJ_EDGE] = 0;
    G.var[V_OBJ_TOUCH] = 0;
    G.var[V_EGO_EDGE] = 0;
    for (int i = 0; i < G.nobjs; i++) {
        agi_obj *o = &G.obj[i];
        if (!is_update(o)) continue;
        if (o->step_count != 0 && --o->step_count != 0) continue;
        o->step_count = o->step_time;
        int edge = 0;
        int ox = o->x, oy = o->y;
        int x = ox, y = oy;
        if (!(o->flags & OF_REPOSITIONED)) {
            x += o->step_size * (int16_t)ds16(0x0A59 + o->dir * 2);
            y += o->step_size * (int16_t)ds16(0x0A6B + o->dir * 2);
        }
        if (x < 0) { x = 0; edge = 4; }
        else if (x + o->xsize > PIC_W) { x = PIC_W - o->xsize; edge = 2; }
        if (y - o->ysize < -1) { y = o->ysize - 1; edge = 1; }
        else if (y > PIC_H - 1) { y = PIC_H - 1; edge = 3; }
        else if (!(o->flags & OF_IGNORE_HORIZ) && G.horizon >= y) { y = G.horizon + 1; edge = 1; }
        o->x = (int16_t)x;
        o->y = (int16_t)y;
        if (collides(o) || !can_be_here(o)) {
            o->x = (int16_t)ox;
            o->y = (int16_t)oy;
            edge = 0;
            obj_fix_position(o);
        }
        if (edge) {
            if (o->num == 0) G.var[V_EGO_EDGE] = (uint8_t)edge;
            else { G.var[V_OBJ_TOUCH] = o->num; G.var[V_OBJ_EDGE] = (uint8_t)edge; }
            if (o->motion == 3) obj_move_done(o);
        }
        o->flags &= ~OF_REPOSITIONED;
    }
}

/* AGI 0563h: loops by direction, cel cycling, then move and redraw. */
void objs_animate(void)
{
    int any = 0;
    for (int i = 0; i < G.nobjs; i++) {
        agi_obj *o = &G.obj[i];
        if (!is_update(o)) continue;
        any = 1;
        int loop = 4;
        if (!(o->flags & OF_FIX_LOOP)) {
            if (o->loop_count == 2 || o->loop_count == 3) loop = G.ds[0x08D5 + o->dir];
            else if (o->loop_count == 4) loop = G.ds[0x08DF + o->dir];
        }
        if (o->step_count == 1 && loop != 4 && loop != o->loop)
            obj_set_loop(o, loop);
        if ((o->flags & OF_CYCLING) && o->cycle_count != 0) {
            if (--o->cycle_count == 0) {
                obj_advance_cel(o);
                o->cycle_count = o->cycle_time;
            }
        }
    }
    if (any) {
        list_erase(&upd_list);
        objs_move();
        list_build(&upd_list, is_update);
        list_draw(&upd_list);
        list_note_moves(&upd_list);
        G.obj[0].flags &= ~(OF_WATER_ONLY | OF_LAND_ONLY);
    }
}

void obj_animate(int n)                                     /* AGI 04F5h */
{
    if (n >= G.nobjs) { agi_fail("animate.obj: object %d is out of range", n); return; } /* error 0Dh */
    agi_obj *o = &G.obj[n];
    if (!(o->flags & OF_ANIMATED)) {
        o->flags = OF_ANIMATED | OF_UPDATE | OF_CYCLING;
        o->motion = 0;
        o->cycle = 0;
        o->dir = 0;
    }
}

void objs_unanimate_all(void)                               /* AGI 053Dh */
{
    objs_erase_all();
    for (int i = 0; i < G.nobjs; i++)
        G.obj[i].flags &= ~(OF_ANIMATED | OF_DRAWN);
}

void objs_note_moves_all(void)                              /* AGI 69E4h */
{
    list_note_moves(&stat_list);
    list_note_moves(&upd_list);
}

void views_forget(void)                                     /* AGI 396Dh (new.room) */
{
    memset(view_loaded, 0, sizeof view_loaded);
}

/* AGI 5707h: draw the cel into the picture for good (add.to.pic), and a
 * box of the control value in the top nibble of the priority byte round
 * its base, unless that is 4 or more. */
void obj_add_to_pic(agi_obj *o)
{
    uint8_t band = pri_table[(uint8_t)o->y % PIC_H];
    if ((o->priority & 0x0F) == 0)
        o->priority |= band;
    {
        uint8_t keep = o->priority;
        o->priority &= 0x0F;                /* the draw shifts the margin out */
        obj_draw_cel(o);
        o->priority = keep;
    }
    if (o->priority > 0x3F)
        return;
    /* height: rows from the base up that share its priority band (+1) */
    int dh = 1;
    for (int cl = (uint8_t)o->y; cl != 0; ) {
        cl--;
        if (pri_table[cl] != band) break;
        dh = (dh + 1) & 0xFF;
    }
    const view_cel *c = &views[o->view].loop[o->loop].cel[o->cel];
    int w = c->w, h = c->h;
    if (h > dh) h = dh;
    uint8_t ctl = o->priority & 0xF0;
    int base = (uint8_t)o->y * PIC_W + (uint8_t)o->x;
#define PUT(i) do { int _i = (i); if (_i >= 0 && _i < PIC_W * PIC_H) G.pic[_i] = (uint8_t)((G.pic[_i] & 0x0F) | ctl); } while (0)
    for (int i = 0; i < (w ? w : 256); i++) PUT(base + i);
    if ((uint8_t)(h - 1) == 0)
        return;
    int di = base;
    for (int k = (uint8_t)(h - 1); k > 0; k--) {
        di -= PIC_W;
        PUT(di);
        PUT(di + w - 1);
    }
    int n = (uint8_t)(w - 2);
    if (n == 0) n = 256;            /* the loop counter wraps, as the original */
    for (int i = 1; i <= n; i++) PUT(di + i);
#undef PUT
}

/* ---- the 2Bh-byte record of an object, as saved games keep it ---- */

static void put16(uint8_t *b, int v) { b[0] = (uint8_t)v; b[1] = (uint8_t)(v >> 8); }
static int get16(const uint8_t *b) { return b[0] | (b[1] << 8); }

/* Pointer fields (+08 +0C +10 +12 +14) hold the port's own stand-ins:
 * what matters to the original is only whether they are 0. */
void obj_pack(const agi_obj *o, uint8_t *b)
{
    memset(b, 0, 0x2B);
    b[0x00] = o->step_time; b[0x01] = o->step_count; b[0x02] = o->num;
    put16(b + 0x03, o->x); put16(b + 0x05, o->y);
    b[0x07] = o->view; put16(b + 0x08, o->view_ofs);
    b[0x0A] = o->loop; b[0x0B] = o->loop_count; put16(b + 0x0C, o->loop_ofs);
    b[0x0E] = o->cel; b[0x0F] = o->cel_count; put16(b + 0x10, o->cel_ofs);
    put16(b + 0x12, o->prev_cel_ofs); put16(b + 0x14, o->blit);
    put16(b + 0x16, o->prev_x); put16(b + 0x18, o->prev_y);
    put16(b + 0x1A, o->xsize); put16(b + 0x1C, o->ysize);
    b[0x1E] = o->step_size; b[0x1F] = o->cycle_time; b[0x20] = o->cycle_count;
    b[0x21] = o->dir; b[0x22] = o->motion; b[0x23] = o->cycle; b[0x24] = o->priority;
    put16(b + 0x25, o->flags);
    memcpy(b + 0x27, o->parm, 4);
}

/* The other way. A pointer that was set gets a stand-in that isn't 0; the
 * real ones come back when restoring sets the views again (AGI 6755h). */
void obj_unpack(agi_obj *o, const uint8_t *b)
{
    o->step_time = b[0x00]; o->step_count = b[0x01]; o->num = b[0x02];
    o->x = (int16_t)get16(b + 0x03); o->y = (int16_t)get16(b + 0x05);
    o->view = b[0x07]; o->view_ofs = get16(b + 0x08) ? o->view + 1 : 0;
    o->loop = b[0x0A]; o->loop_count = b[0x0B]; o->loop_ofs = get16(b + 0x0C) ? o->loop + 1 : 0;
    o->cel = b[0x0E]; o->cel_count = b[0x0F];
    o->cel_ofs = get16(b + 0x10) ? 1 : 0;
    o->prev_cel_ofs = get16(b + 0x12) ? (get16(b + 0x12) == get16(b + 0x10) ? o->cel_ofs : -1) : 0;
    o->blit = 0;
    o->prev_x = (int16_t)get16(b + 0x16); o->prev_y = (int16_t)get16(b + 0x18);
    o->xsize = (int16_t)get16(b + 0x1A); o->ysize = (int16_t)get16(b + 0x1C);
    o->step_size = b[0x1E]; o->cycle_time = b[0x1F]; o->cycle_count = b[0x20];
    o->dir = b[0x21]; o->motion = b[0x22]; o->cycle = b[0x23]; o->priority = b[0x24];
    o->flags = (uint16_t)get16(b + 0x25);
    memcpy(o->parm, b + 0x27, 4);
}
