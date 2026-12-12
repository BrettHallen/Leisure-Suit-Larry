/* lslrun - run the interpreter with no window, for checks.
 *
 *   lslrun GAME_DIR REPLAY OUT.jsonl
 *
 * REPLAY is written by test/lockstep.py from what agisim.py recorded while
 * the original interpreter ran: for each cycle, the 60 Hz timer ticks it
 * got, its clock, and the keys and BIOS time reads that came in. lslrun
 * gives the port exactly the same, and writes the state at the start of
 * every cycle in the same form as agisim's state.jsonl so the two can be
 * compared. It stops at the end of the replay, or at the first command the
 * port can't do yet (that is printed).
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "agi.h"
#include "text.h"
#include "trace.h"
#include "font.h"
#include "render.h"
#include "objs.h"
#include "save.h"

#define MAXQ 4096

typedef struct {
    int cycle, ticks;
    unsigned long clock;
    int frac, v[4];
    int nkeys, key[64], busy[64], at[64];
    int ntimes, time[8];
} rcycle;

static rcycle *rc;
static int nrc;

/* BIOS keyboard buffer and the keys waiting for a "busy" moment */
static int bios[MAXQ], nb;
static int pend[MAXQ], pend_at[MAXQ], np;
static long abs_ticks;              /* the original's timer tick count */
static unsigned short times[64];
static int ntimes, time_at;
static long ticks_this_cycle, busy_calls;

/* Scroll Lock: agisim records it as key -1, which the BIOS keeps as a
 * toggle in the shift state, not in the buffer. */
static int scroll_lock;
static void bios_put(int k)
{
    if (k == -1) scroll_lock ^= 0x10;
    else bios[nb++] = k;
}
static int h_shift_state(void *ud) { (void)ud; return scroll_lock; }
static int h_key_ready(void *ud) { (void)ud; return nb > 0; }
static int h_key_read(void *ud)
{
    (void)ud;
    if (!nb) return 0;
    int k = bios[0];
    memmove(bios, bios + 1, (size_t)--nb * sizeof bios[0]);
    return k;
}
static uint16_t h_bios_ticks(void *ud)
{
    (void)ud;
    if (time_at < ntimes) return times[time_at++];
    fprintf(stderr, "lslrun: the port read the BIOS time more often than the original\n");
    return 1;
}
static void h_wait(void *ud, int busy)
{
    (void)ud;
    if (busy) {
        if (++busy_calls > 200000) {
            agi_fail("waiting for a key that never came (replay ended?)");
            return;
        }
        if (np && abs_ticks >= pend_at[0]) {   /* the key comes instead of a tick, as in agisim */
            bios_put(pend[0]);
            memmove(pend, pend + 1, (size_t)--np * sizeof pend[0]);
            memmove(pend_at, pend_at + 1, (size_t)np * sizeof pend_at[0]);
            return;
        }
    }
    abs_ticks++;                        /* (agisim counts the tick before its int 8) */
    agi_tick60();
    ticks_this_cycle++;
}

/* LSLRUN_SOUND=FILE: what the sound player writes, as agisim's sound.txt
 * has it (tick, port, value), for test/soundcmp.py. */
static FILE *sound_log;
static void h_sound(void *ud, int what, int value)
{
    (void)ud;
    if (!sound_log) return;
    if (what == SOUND_SPEAKER)
        fprintf(sound_log, "%ld 43 B6\n%ld 42 %02X\n%ld 42 %02X\n%ld 61 03\n", abs_ticks, abs_ticks,
                value & 0xFF, abs_ticks, (value >> 8) & 0xFF, abs_ticks);
    else if (what == SOUND_SPEAKER_OFF)
        fprintf(sound_log, "%ld 61 00\n", abs_ticks);
    else
        fprintf(sound_log, "%ld C0 %02X\n", abs_ticks, value & 0xFF);
}

static void hexbytes(FILE *f, const uint8_t *p, size_t n)
{
    for (size_t i = 0; i < n; i++) fprintf(f, "%02x", p[i]);
}

static uint32_t crc32_of(const uint8_t *p, size_t n)     /* zlib's CRC-32 */
{
    uint32_t c = 0xFFFFFFFFu;
    for (size_t i = 0; i < n; i++) {
        c ^= p[i];
        for (int k = 0; k < 8; k++) c = (c >> 1) ^ (0xEDB88320u & (0u - (c & 1)));
    }
    return c ^ 0xFFFFFFFFu;
}

/* LSLRUN_SHOT=N: write the screen at the start of cycle N (with
 * LSLRUN_SHOT=msg every message box, with LSLRUN_SHOT=end where the replay
 * stops) as port_screen_*.ppm, plus .pgm with the palette indices. The
 * display is LSLRUN_DISPLAY's; EGA/CGA text uses the ROM font if found. */
static void shot(const char *name)
{
    static screen s;
    static uint8_t font[256][8];
    if (!font_find(font, G.game->dir))
        font_fallback(font);
    render_game(&s, font);
    FILE *f = fopen(name, "wb");
    if (!f) return;
    fprintf(f, "P6\n%d %d\n255\n", s.w, s.h);
    for (int i = 0; i < s.w * s.h; i++) {
        uint32_t c = s.palette[s.pix[i]];
        fputc((int)(c >> 16) & 255, f); fputc((int)(c >> 8) & 255, f); fputc((int)c & 255, f);
    }
    fclose(f);
    /* the palette indices too (P5, one byte a dot), for test/screencmp.py */
    char pgm[80];
    snprintf(pgm, sizeof pgm, "%.60s.pgm", name);
    char *dot = strstr(pgm, ".ppm");
    if (dot) strcpy(dot, ".pgm");
    f = fopen(pgm, "wb");
    if (!f) return;
    fprintf(f, "P5\n%d %d\n255\n", s.w, s.h);
    fwrite(s.pix, 1, (size_t)s.w * s.h, f);
    fclose(f);
}

static void h_message(void *ud, const char *text)
{
    static int n;
    (void)ud; (void)text;
    const char *sh = getenv("LSLRUN_SHOT");
    if (sh && !strcmp(sh, "msg")) {
        char name[64];
        snprintf(name, sizeof name, "port_msg_%d.ppm", ++n);
        shot(name);
    }
}

static void dump(FILE *f, int cycle)
{
    const char *sh = getenv("LSLRUN_SHOT");
    if (sh && atoi(sh) == cycle && strcmp(sh, "msg")) {
        char name[64];
        snprintf(name, sizeof name, "port_screen_%d.ppm", cycle);
        shot(name);
    }
    uint8_t flags[32] = {0}, rec[0x2B];
    for (int i = 0; i < 256; i++)
        if (G.flag[i]) flags[i / 8] |= (uint8_t)(0x80 >> (i % 8));
    fprintf(f, "{\"cycle\": %d, \"room\": %d, \"clock\": [%lu, %d], \"pic_crc\": %lu, \"vars\": \"", cycle,
            G.var[0], (unsigned long)G.ticks, G.clock_frac, (unsigned long)crc32_of(G.pic, sizeof G.pic));
    if (getenv("LSLRUN_PIC") && atoi(getenv("LSLRUN_PIC")) == cycle) {
        FILE *pf = fopen("port_picture.bin", "wb");
        if (pf) { fwrite(G.pic, 1, sizeof G.pic, pf); fclose(pf); }
    }
    hexbytes(f, G.var, 256);
    fprintf(f, "\", \"flags\": \"");
    hexbytes(f, flags, 32);
    fprintf(f, "\", \"objects\": \"");
    for (int i = 0; i < G.nobjs; i++) { obj_pack(&G.obj[i], rec); hexbytes(f, rec, 0x2B); }
    fprintf(f, "\", \"text\": \"");
    for (int r = 0; r < 25; r++) {
        for (int c = 0; c < 40; c++) {
            char ch = text_cells[r][c];
            if (ch == '"' || ch == '\\') fputc('\\', f);
            fputc(ch, f);
        }
        fprintf(f, "\\n");
    }
    fprintf(f, "\"}\n");
}

static int read_replay(const char *path)
{
    FILE *f = fopen(path, "r");
    char line[256];
    int cap = 0;
    if (!f) return 0;
    while (fgets(line, sizeof line, f)) {
        if (line[0] == 'C') {
            if (nrc == cap) { cap = cap ? cap * 2 : 1024; rc = realloc(rc, (size_t)cap * sizeof *rc); }
            rcycle *r = &rc[nrc++];
            memset(r, 0, sizeof *r);
            sscanf(line + 1, "%d %d %lu %d %d %d %d %d", &r->cycle, &r->ticks, &r->clock, &r->frac,
                   &r->v[0], &r->v[1], &r->v[2], &r->v[3]);
        } else if (line[0] == 'K' && nrc) {
            rcycle *r = &rc[nrc - 1];
            if (r->nkeys < 64) {
                sscanf(line + 1, "%d %d %d", &r->key[r->nkeys], &r->busy[r->nkeys], &r->at[r->nkeys]);
                r->nkeys++;
            }
        } else if (line[0] == 'T' && nrc) {
            rcycle *r = &rc[nrc - 1];
            if (r->ntimes < 8) sscanf(line + 1, "%d", &r->time[r->ntimes++]);
        }
    }
    fclose(f);
    return 1;
}

int main(int argc, char **argv)
{
    static agi_game game;
    char err[256];
    if (argc != 4) {
        fprintf(stderr, "usage: lslrun GAME_DIR REPLAY OUT.jsonl\n");
        return 2;
    }
    if (game_open(&game, argv[1], err, sizeof err) != 0) { fprintf(stderr, "lslrun: %s\n", err); return 1; }
    if (!read_replay(argv[2])) { fprintf(stderr, "lslrun: can't read %s\n", argv[2]); return 1; }
    FILE *out = fopen(argv[3], "w");
    if (!out) { fprintf(stderr, "lslrun: can't write %s\n", argv[3]); return 1; }

    agi_host host = { h_key_ready, h_key_read, h_bios_ticks, h_wait, h_sound, h_message, h_shift_state, NULL };
    if (getenv("LSLRUN_SOUND")) sound_log = fopen(getenv("LSLRUN_SOUND"), "w");
    if (getenv("LSLRUN_MACHINE")) agi_start_machine = atoi(getenv("LSLRUN_MACHINE"));
    save_set_folder(getenv("LSLRUN_SAVES") ? getenv("LSLRUN_SAVES") : "lslrun_saves");
    int display = getenv("LSLRUN_DISPLAY") ? atoi(getenv("LSLRUN_DISPLAY")) : 3;   /* as v26 */
    if (!agi_init(&game, &host, display, err, sizeof err)) { fprintf(stderr, "lslrun: %s\n", err); return 1; }

    /* Record c is the state at the start of cycle c; its events and ticks
     * are what happened during cycle c - 1. */
    for (int i = 0; i + 1 < nrc; i++) {
        const rcycle *now = &rc[i], *next = &rc[i + 1];
        dump(out, now->cycle);
        /* The clock is outside the game: take the original's. */
        G.ticks = (uint32_t)now->clock;
        G.clock_frac = now->frac;
        G.var[V_SECONDS] = (uint8_t)now->v[0]; G.var[V_MINUTES] = (uint8_t)now->v[1];
        G.var[V_HOURS] = (uint8_t)now->v[2]; G.var[V_DAYS] = (uint8_t)now->v[3];
        for (int k = 0; k < next->nkeys; k++) {
            if (next->busy[k]) { pend_at[np] = next->at[k]; pend[np++] = next->key[k]; }
            else bios_put(next->key[k]);
        }
        for (int k = 0; k < next->ntimes; k++) times[ntimes++] = (unsigned short)next->time[k];
        ticks_this_cycle = 0;
        busy_calls = 0;
        abs_ticks = now->ticks;
        agi_cycle();
        if (G.error[0] || G.quit) {
            if (next->cycle >= 0) dump(out, next->cycle);
            break;
        }
        if (next->cycle >= 0)
            while (ticks_this_cycle < next->ticks - now->ticks) {
                abs_ticks++;
                agi_tick60();
                ticks_this_cycle++;
            }
    }
    if (!G.error[0] && !G.quit && nrc && rc[nrc - 1].cycle >= 0)
        dump(out, rc[nrc - 1].cycle);
    fclose(out);
    if (sound_log) fclose(sound_log);
    if (getenv("LSLRUN_SHOT") && !strcmp(getenv("LSLRUN_SHOT"), "end"))
    {
        shot("port_screen_end.ppm");    /* where the replay stopped */
        FILE *hf = fopen("port_hercbuf.bin", "wb");
        if (hf) { fwrite(G.herc, 1, sizeof G.herc, hf); fclose(hf); }
    }
    if (getenv("LSLRUN_TEXT"))          /* the text grid, the trace window over it */
        for (int r = 0; r < 25; r++) {
            char row[41];
            memcpy(row, text_cells[r], sizeof row);
            if (trace_box.open && r >= trace_box.top && r <= trace_box.bottom)
                for (int c = 0; c < 40; c++)
                    if ((c >= trace_box.left && c <= trace_box.right) || trace_box.used[r][c])
                        row[c] = trace_box.cells[r][c];
            fprintf(stderr, "%s\n", row);
        }
    if (G.error[0]) {
        fprintf(stderr, "lslrun: stopped: %s\n", G.error);
        return 3;
    }
    return 0;
}
