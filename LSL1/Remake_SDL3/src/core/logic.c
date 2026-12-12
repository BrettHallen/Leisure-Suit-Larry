/* logic.c - running the game's logic scripts: a port of the AGI v2.917
 * logic loader (AGI 117Dh, 119Ah), call (AGI 12AEh), the bytecode runner
 * (AGI 293Ch), the condition tests (AGI 07E3h and the table at DS:08F5) and
 * the input event queue (AGI 44A9h..46E8h).
 */
#include <stdlib.h>
#include <string.h>
#include "agi.h"
#include "save.h"
#include "trace.h"
#include "cmds.h"
#include "objs.h"

/* ---- events (DS:11B2..1202: 20 entries; DS:1202 write, DS:1204 read) ---- */

int event_push(int type, int value)                         /* AGI 44A9h */
{
    int at = G.ev_head;
    G.events[at].type = (uint16_t)type;
    G.events[at].value = (uint16_t)value;
    G.ev_head = (at + 1) % 20;
    if (G.ev_head == G.ev_tail) {   /* full: the new event is dropped */
        G.ev_head = at;
        return 0;
    }
    return 1;
}

agi_event *event_get(void)                                  /* AGI 44F9h */
{
    agi_event *e;
    if (G.ev_head == G.ev_tail)
        return NULL;
    e = &G.events[G.ev_tail];
    G.ev_tail = (G.ev_tail + 1) % 20;
    return e;
}

/* Joystick buttons come in as these "keys" and count as Enter or Esc. */
static void event_buttons(agi_event *e)                     /* AGI 4634h */
{
    if (e->type != EV_KEY)
        return;
    if (e->value == 0x101 || e->value == 0x301)
        e->value = 0x0D;
    else if (e->value == 0x201 || e->value == 0x401)
        e->value = 0x1B;
}

int event_key(void)                                         /* AGI 459Eh */
{
    agi_event *e = event_get();
    if (!e)
        return 0;
    event_buttons(e);
    return e->type == EV_KEY ? e->value : -1;
}

/* ---- logic resources ---- */

static const char avis[] = "Avis Durgan";                   /* DS:08E9 */

static int logic_open(int n)                                /* AGI 119Ah */
{
    agi_logic *l = &G.logic[n];
    size_t len;
    const uint8_t *d = game_resource(G.game, RES_LOGIC, n, &len);
    if (!d || len < 2) {
        agi_fail("logic %d is missing", n);
        return 0;
    }
    static int loads;
    memset(l, 0, sizeof *l);
    l->order = ++loads;
    l->data = d;
    l->len = len;
    l->code = l->scan = d + 2;
    size_t msgs = 2 + (size_t)(d[0] | (d[1] << 8));
    if (msgs < len) {
        l->nmsgs = d[msgs];
        const uint8_t *base = d + msgs + 1;     /* message offsets count from here */
        size_t avail = len - (msgs + 1);
        l->msgs = malloc(avail + 1);
        if (!l->msgs) {
            agi_fail("out of memory");
            return 0;
        }
        memcpy(l->msgs, base, avail);
        l->msgs[avail] = 0;
        /* Decrypt from the end of the offset table (AGI 07ABh). */
        size_t text = (size_t)(l->nmsgs + 1) * 2;
        size_t end = avail;
        if (avail >= 2) {
            size_t e = (size_t)(base[0] | (base[1] << 8));
            if (e < end) end = e;
        }
        for (size_t i = text, k = 0; i < end; i++) {
            l->msgs[i] ^= avis[k++];
            if (!avis[k]) k = 0;
        }
        for (int m = 1; m <= l->nmsgs && (size_t)(m * 2 + 1) < avail; m++) {
            size_t o = (size_t)(base[m * 2] | (base[m * 2 + 1] << 8));
            l->msg[m] = (o && o < avail) ? l->msgs + o : NULL;
        }
    }
    return 1;
}

void logic_unload(int n)                              /* AGI 143Ch */
{
    free(G.logic[n].msgs);
    memset(&G.logic[n], 0, sizeof G.logic[n]);
}

/* AGI 119Ah: load it if it isn't (nothing goes in the script). */
int logic_load_unrecorded(int n)
{
    if (!G.logic[n].data) {
        objs_erase_all();
        if (!logic_open(n))
            return 0;
        objs_draw_all();
    }
    return 1;
}

int logic_load(int n)                                       /* AGI 117Dh */
{
    if (!G.logic[n].data) {
        objs_erase_all();
        if (!logic_open(n))
            return 0;
        objs_draw_all();
    }
    G.logic[n].loaded = 1;
    script_add(0, n);                                       /* AGI 1190h */
    return 1;
}

const char *logic_msg(int n)
{
    if (!G.cur || n < 1 || n > G.cur->nmsgs)
        return NULL;
    return G.cur->msg[n];
}

/* ---- tests (AGI 07E3h; table DS:08F5: handler, arg count) ---- */

static int strings_equal(int a, int b)                      /* AGI 0EACh */
{
    char x[41], y[41];
    const char *src[2] = { G.strings[a % 24], G.strings[b % 24] };
    char *dst[2] = { x, y };
    for (int k = 0; k < 2; k++) {           /* AGI 0EF8h: drop " \t.,;:'!-", lower case */
        const char *s = src[k];
        char *d = dst[k];
        for (int i = 0; i < 40 && s[i]; i++) {
            if (strchr(" \t.,;:'!-", s[i]))
                continue;
            *d++ = (s[i] >= 'A' && s[i] <= 'Z') ? s[i] + 32 : s[i];
        }
        *d = 0;
    }
    return strcmp(x, y) == 0;
}

static agi_obj *obj_arg(int n);

static int test(int t, const uint8_t **pp)
{
    const uint8_t *p = *pp;
    int r = 0;
    switch (t) {
    case 0x00: r = 0; break;                                        /* false */
    case 0x01: r = G.var[p[0]] == p[1]; p += 2; break;              /* equaln */
    case 0x02: r = G.var[p[0]] == G.var[p[1]]; p += 2; break;       /* equalv */
    case 0x03: r = G.var[p[0]] < p[1]; p += 2; break;               /* lessn */
    case 0x04: r = G.var[p[0]] < G.var[p[1]]; p += 2; break;        /* lessv */
    case 0x05: r = G.var[p[0]] > p[1]; p += 2; break;               /* greatern */
    case 0x06: r = G.var[p[0]] > G.var[p[1]]; p += 2; break;        /* greaterv */
    case 0x07: r = flag_isset(p[0]); p += 1; break;                 /* isset */
    case 0x08: r = flag_isset(G.var[p[0]]); p += 1; break;          /* isset.v */
    case 0x09: r = G.item_room[p[0]] == 0xFF; p += 1; break;        /* has (AGI 08ADh) */
    case 0x0A: r = G.item_room[p[0]] == G.var[p[1]]; p += 2; break; /* obj.in.room */
    case 0x0B: case 0x10: case 0x11: case 0x12: {                   /* posn family (AGI 08C6h..091Ah) */
        agi_obj *o = obj_arg(p[0]);
        /* Byte compares of the low bytes, as the original. */
        uint8_t x1 = (uint8_t)o->x, x2 = x1, y = (uint8_t)o->y;
        if (t == 0x11) { x1 = (uint8_t)(x1 + (uint8_t)o->xsize / 2); x2 = x1; }      /* center.posn */
        else if (t == 0x12) { x1 = (uint8_t)(x1 + o->xsize - 1); x2 = x1; }        /* right.posn */
        else if (t == 0x10) { x2 = (uint8_t)(x2 + o->xsize - 1); }                 /* obj.in.box */
        r = x1 >= p[1] && y >= p[2] && x2 <= p[3] && y <= p[4];
        p += 5;
        break;
    }
    case 0x0C: r = G.controller[p[0] % 50]; p += 1; break;          /* controller */
    case 0x0D:                                                      /* have.key (AGI 09BEh) */
        if (G.var[V_KEY]) { r = 1; break; }
        {
            int k;
            do {
                /* Logic 55 (F1) loops on have.key inside one cycle; on a PC
                 * the timer keeps running and brings the keys in. From the
                 * second read in a cycle on, a read with nothing waiting
                 * lets a tick pass (or a key come), as agisim does. */
                if (++G.have_key_reads >= 2 && G.ev_head == G.ev_tail)
                    agi_wait(1);
                k = event_key();                                    /* AGI 09C5h */
            } while (k == -1 && !G.error[0] && !G.quit);
            if (k & 0xFF) { G.var[V_KEY] = (uint8_t)k; r = 1; }
        }
        break;
    case 0x0E: {                                                    /* said (AGI 095Ch) */
        int cx = *p++;
        int dx = G.nwords, bx = 0;
        /* No words typed: dx = 0, so said() with no words matches. Already
         * matched (f4) or no new input (f2 clear): dx stays non-zero, no match. */
        if (dx != 0 && !flag_isset(F_PARSED) && flag_isset(F_INPUT)) {
            while (cx) {
                int w = p[0] | (p[1] << 8);
                p += 2; cx--;
                if (w == 9999) { p += cx * 2; cx = 0; dx = 0; break; }
                if (dx == 0) { dx = 1; break; }
                if (w != G.words[bx] && w != 1) break;
                bx++; dx--;
            }
        }
        if ((cx | dx) == 0) { flag_set(F_PARSED); r = 1; }
        else { p += cx * 2; r = 0; }
        break;
    }
    case 0x0F: r = strings_equal(p[0], p[1]); p += 2; break;        /* compare.strings */
    default:
        agi_fail("unknown test %d", t);
        r = 0;
        break;
    }
    *pp = p;
    return r;
}

static agi_obj *obj_arg(int n)
{
    if (n >= G.nobjs) {
        agi_fail("object %d is out of range", n);  /* error 0Dh in the original */
        n = 0;
    }
    return &G.obj[n];
}

static int test_argc(int t) { return G.ds[0x08F5 + t * 4 + 2]; }

/* ---- the bytecode runner (AGI 293Ch) ---- */

static const uint8_t *run(const uint8_t *p)
{
    for (;;) {
        uint8_t op = *p++;
        if (op == 0x00)
            return p;                               /* return */
        if (op == 0xFE) {                           /* goto */
            int16_t d = (int16_t)(p[0] | (p[1] << 8));
            p += 2 + d;
            continue;
        }
        if (op != 0xFF) {                           /* an action (AGI 02C4h) */
            if (trace_state == 1 && op <= 0xAD)
                trace_action(op, p);                /* AGI 02DAh */
            if (G.quit || G.error[0])
                return NULL;
            p = cmd_run(op, p);
            if (!p || G.error[0])
                return NULL;
            continue;
        }
        /* if: tests up to the next FFh, then a 2-byte jump over the block */
        int in_or = 0, not = 0;
        for (;;) {
            uint8_t c = *p++;
            if (c == 0xFC) {
                if (in_or) goto cond_false;         /* an or with nothing true */
                in_or = 1;
                continue;
            }
            if (c == 0xFF) { p += 2; break; }       /* all true: run the block */
            if (c == 0xFD) { not ^= 1; continue; }
            const uint8_t *tp = p - 1;              /* DS:0941 */
            int r = test(c, &p);
            if (trace_state == 1 && !G.error[0])
                trace_test(r, tp);                  /* AGI 07FBh: before any ! */
            r ^= not;
            not = 0;
            if (G.error[0]) return NULL;
            if (r) {
                if (in_or) {                        /* skip to the end of the or */
                    in_or = 0;
                    for (;;) {
                        c = *p++;
                        if (c == 0xFC) break;
                        if (c > 0xFC) continue;
                        if (c == 0x0E) p += 1 + p[0] * 2;
                        else p += test_argc(c);
                    }
                }
                continue;
            }
            if (in_or) continue;
cond_false:
            /* skip the rest of the tests, then jump over the block */
            for (;;) {
                c = *p++;
                if (c == 0xFF) break;
                if (c >= 0xFC) continue;
                if (c == 0x0E) p += 1 + p[0] * 2;
                else p += test_argc(c);
            }
            {
                int16_t d = (int16_t)(p[0] | (p[1] << 8));
                p += 2 + d;
            }
            break;
        }
    }
}

int logic_call(int n)                                       /* AGI 12AEh */
{
    agi_logic *saved = G.cur;
    int temporary = 0;
    n &= 255;
    if (!G.logic[n].data) {
        objs_erase_all();
        if (!logic_open(n)) return 1;
        objs_draw_all();
        temporary = 1;
    }
    G.cur = &G.logic[n];
    trace_logic_called(n);                                  /* AGI 12E6h */
    const uint8_t *r = run(G.cur->scan);
    if (temporary) {
        objs_erase_all();
        logic_unload(n);
        objs_draw_all();
    }
    G.cur = saved;
    return r != NULL;
}
