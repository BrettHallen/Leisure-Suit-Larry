/* agi.c - the interpreter's state, start-up, timer and main loop: a port of
 * AGI v2.917's main loop (AGI 0150h), its event handling (AGI 357Ch), its
 * timer interrupts (AGI 845Ah, 8485h, 7E35h) and random numbers (AGI 70F9h).
 */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "agi.h"
#include "herc.h"
#include "cmds.h"
#include "files.h"
#include "sound.h"
#include "text.h"
#include "objs.h"
#include "save.h"
#include "trace.h"

agi_state G;

void agi_fail(const char *fmt, ...)
{
    va_list ap;
    if (G.error[0]) return;         /* keep the first */
    va_start(ap, fmt);
    vsnprintf(G.error, sizeof G.error, fmt, ap);
    va_end(ap);
}

int agi_start_machine;

uint8_t agi_random(void)                                    /* AGI 70F9h */
{
    if (G.rand_seed == 0)
        G.rand_seed = G.host.bios_ticks ? G.host.bios_ticks(G.host.ud) : 1;
    G.rand_seed = (uint16_t)(G.rand_seed * 0x7C4D + 1);
    return (uint8_t)((G.rand_seed & 0xFF) ^ (G.rand_seed >> 8));
}

/* ---- timer ---- */

/* AGI 467Fh: keys from the BIOS into the event queue, arrow keys as
 * directions (table DS:16A9). */
static void keys_to_events(void)
{
    for (;;) {
        trace_poll_shift();                                 /* AGI 59C1h: Scroll Lock first */
        if (!G.host.key_ready || !G.host.key_ready(G.host.ud))
            break;
        int k = G.host.key_read(G.host.ud);                 /* AGI 59C1h */
        if (k & 0xFF) k &= 0xFF;
        if (k == 0) break;
        int dir = -1;
        for (int t = 0x16A9; ds16(t) != 0; t += 4)          /* AGI 46B6h */
            if (ds16(t) == k) { dir = ds16(t + 2); break; }
        if (dir != -1) event_push(EV_DIR, dir);
        else event_push(EV_KEY, k);
    }
}

void agi_tick(void)                                         /* AGI 7E35h */
{
    G.ticks++;
    keys_to_events();                                       /* AGI 449Ah */
    if (G.clock_paused) return;
    G.cycle_ticks++;
    G.clock_frac++;
    while (G.clock_frac >= 20) {
        G.clock_frac -= 20;
        if (++G.var[V_SECONDS] >= 60) {
            G.var[V_SECONDS] = 0;
            if (++G.var[V_MINUTES] >= 60) {
                G.var[V_MINUTES] = 0;
                if (++G.var[V_HOURS] >= 24) {
                    G.var[V_HOURS] = 0;
                    G.var[V_DAYS]++;
                }
            }
        }
    }
}

void agi_tick60(void)                                       /* AGI 845Ah */
{
    sound_tick60();
    if (--G.tick60 == 0) {
        G.tick60 = 3;
        agi_tick();
    }
}

void agi_wait(int busy)
{
    if (G.host.wait) G.host.wait(G.host.ud, busy);
    else agi_tick60();
}

/* ---- start-up ---- */

static const char avis[] = "Avis Durgan";

static int load_object_file(char *err, size_t errlen)
{
    size_t len;
    uint8_t *d = file_read_ci(G.game->dir, "OBJECT", &len);
    if (!d || len < 3) {
        snprintf(err, errlen, "OBJECT is missing");
        free(d);
        return 0;
    }
    for (size_t i = 0; i < len; i++) d[i] ^= (uint8_t)avis[i % 11];
    size_t names = (size_t)(d[0] | (d[1] << 8));
    G.nobjs = d[2] + 1;
    G.nitems = (int)(names / 3);
    if (G.nitems > 256) G.nitems = 256;
    for (int i = 0; i < G.nitems; i++) {
        size_t p = 3 + (size_t)i * 3;
        if (p + 2 >= len) { G.nitems = i; break; }
        size_t n = 3 + (size_t)(d[p] | (d[p + 1] << 8));
        G.item_name[i] = n < len ? (const char *)d + n : "";
        G.item_room[i] = d[p + 2];
    }
    G.object_file = d;
    G.object_file_len = len;
    return 1;
}

/* AGI 0FA5h: the start of a game (also used by restart.game). */
void agi_reset(void)
{
    G.nobjs = G.object_file[2] + 1;
    if (G.nobjs > AGI_MAX_OBJS) G.nobjs = AGI_MAX_OBJS;
    memset(G.obj, 0, sizeof G.obj);
    for (int i = 0; i < G.nobjs; i++)
        G.obj[i].num = (uint8_t)i;
    memset(G.var, 0, sizeof G.var);
    memset(G.flag, 0, sizeof G.flag);                       /* AGI 7463h */
    memset(G.controller, 0, sizeof G.controller);
    for (int i = 1; i < 256; i++)                           /* AGI 10D0h */
        if (G.logic[i].data) logic_unload(i);
    views_forget();
    pictures_forget();
    sound_forget();
    objs_forget();
    G.var[V_COMPUTER] = (uint8_t)G.machine;
    G.var[V_MONITOR] = (uint8_t)G.display_type;
    G.var[V_INPUT_LEN] = 41;
    flag_set(F_NEW_ROOM);
    G.player_control = 1;
    G.picture = 0;
    G.block_on = 0;
    if (G.machine == 0) {
        G.var[V_SOUND_TYPE] = 1;
    } else {
        G.var[V_SOUND_TYPE] = 3;
        flag_set(F_LOGIC0_FIRST);
    }
}

int agi_herc_font(void)                                     /* AGI 42BDh */
{
    if (!G.herc_font)
        G.herc_font = file_read_ci(G.game->dir, "HGC_FONT", &G.herc_font_len);
    return G.herc_font != NULL;
}

int agi_init(agi_game *game, const agi_host *host, int display_type, char *err, size_t errlen)
{
    free(G.object_file);
    free(G.herc_font);
    for (int i = 0; i < 256; i++) free(G.logic[i].msgs);
    objs_forget();
    memset(&G, 0, sizeof G);
    G.game = game;
    G.host = *host;
    G.ds = game->agidata;
    G.display_type = display_type;
    if (drv_tables_load(&G.tables, game, err, errlen) != 0)
        return 0;
    if (!load_object_file(err, errlen))
        return 0;
    G.words_tok = file_read_ci(game->dir, "WORDS.TOK", &G.words_tok_len);
    if (!G.words_tok) {
        snprintf(err, errlen, "WORDS.TOK is missing");
        return 0;
    }
    if (display_type == 2 && !agi_herc_font()) {
        snprintf(err, errlen, "HGC_FONT is missing (the Hercules letters)");
        return 0;
    }
    objs_init();
    text_init();
    trace_init();
    save_init();
    views_forget();
    pictures_forget();
    sound_forget();
    memset(G.pic, 0x40, sizeof G.pic);                      /* AGI 518Fh: black, priority 4 */
    herc_convert();                                         /* AGI 519Ch */
    G.tick60 = 3;
    G.machine = agi_start_machine;                          /* DS:1126 (-p 0, -t 2, -s 8) */
    agi_reset();
    if (!logic_load(0)) {
        snprintf(err, errlen, "%s", G.error);
        return 0;
    }
    flag_set(F_SOUND);
    return 1;
}

/* ---- one cycle ---- */

/* AGI 46E8h: on a Tandy the number keys move ego too (table DS:16CD). */
void event_numpad(agi_event *e)
{
    if (G.machine != 2) return;
    for (int t = 0x16CD; ds16(t) != 0; t += 4)
        if (ds16(t) == e->value) { e->type = EV_DIR; e->value = ds16(t + 2); return; }
}

static void events_process(void)                            /* AGI 357Ch */
{
    agi_event *e;
    G.var[V_KEY] = 0;
    G.var[V_UNKNOWN_WORD] = 0;
    menu_run_if_requested();
    while ((e = event_get()) != NULL) {
        if (e->type == EV_KEY) {                            /* AGI 4566h: set.key */
            for (int i = 0; i < 39 && G.key_map[i][0]; i++)
                if (G.key_map[i][0] == e->value) {
                    e->type = EV_CONTROLLER;
                    e->value = G.key_map[i][1];
                    break;
                }
            event_numpad(e);
        }
        switch (e->type) {
        case EV_KEY:
            G.var[V_KEY] = (uint8_t)e->value;
            /* Remake addition (not in the original): with the quiz cheat on,
             * X answers an age-quiz question correctly. The quiz is room 6;
             * v93 holds the right answer (1-4, or 0 = any). */
            if (G.quiz_cheat && G.var[0] == 6 && (e->value == 'x' || e->value == 'X'))
                G.var[V_KEY] = (uint8_t)('a' + (G.var[93] >= 1 && G.var[93] <= 4 ? G.var[93] - 1 : 0));
            if (G.input_enabled) {
                int k = input_key(e->value);
                if (k != e->value)              /* Hercules: the box ended with Enter (AGI 35ECh) */
                    G.var[V_KEY] = (uint8_t)k;
            }
            break;
        case EV_DIR:
            G.var[V_EGO_DIR] = (uint8_t)(e->value == G.obj[0].dir ? 0 : e->value);
            if (G.player_control)
                G.obj[0].motion = 0;
            break;
        case EV_CONTROLLER:
            if (e->value < 50) G.controller[e->value] = 1;
            break;
        }
        if (G.error[0]) return;
    }
}

void agi_cycle(void)                                        /* AGI 015Bh */
{
    /* AGI 7EB1h: wait until v10 ticks of 1/20 s have gone by. Every cycle
     * waits for at least one 60 Hz timer tick, so even at speed 0 the game
     * runs at most 60 cycles a second and keys come in (the timer takes them
     * from the keyboard). On a 1987 PC the work of a cycle took longer. */
    do agi_wait(0);
    while (G.cycle_ticks < G.var[V_CYCLE_DELAY] && !G.quit && !G.error[0]);
    G.cycle_ticks = 0;
    G.have_key_reads = 0;

    memset(G.controller, 0, sizeof G.controller);           /* AGI 4C23h */
    flag_reset(F_INPUT);
    flag_reset(F_PARSED);
    events_process();
    if (G.error[0]) return;
    if (!G.player_control)
        G.var[V_EGO_DIR] = G.obj[0].dir;
    else
        G.obj[0].dir = G.var[V_EGO_DIR];
    objs_motion();                                          /* AGI 0644h */

    int score = G.var[V_SCORE];
    int sound = flag_isset(F_SOUND);
    while (!logic_call(0)) {                                /* a new room: run logic 0 again */
        if (G.quit || G.error[0]) return;
        G.var[V_UNKNOWN_WORD] = 0;
        G.var[V_OBJ_EDGE] = 0;
        G.var[V_OBJ_TOUCH] = 0;
        flag_reset(F_INPUT);
        score = G.var[V_SCORE];
    }
    if (G.error[0] || G.quit) return;
    G.obj[0].dir = G.var[V_EGO_DIR];
    if (score != G.var[V_SCORE] || sound != flag_isset(F_SOUND))
        text_status_update();
    G.var[V_OBJ_EDGE] = 0;
    G.var[V_OBJ_TOUCH] = 0;
    flag_reset(F_NEW_ROOM);
    flag_reset(F_RESTART);
    flag_reset(F_RESTORED);
    if (!G.text_mode)
        objs_animate();                                     /* AGI 0563h */
}
