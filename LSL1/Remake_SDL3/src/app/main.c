/* main.c - Leisure Suit Larry 1 desktop remake.
 *
 *   lsl1 [GAME_FOLDER]            play the game (step 3: EGA, fallback font)
 *   lsl1 --viewer [GAME_FOLDER]   the picture and view viewer from step 1
 *
 * The game runs the interpreter in src/core. It calls back here whenever
 * the original would wait for its 60 Hz timer: that is where the window is
 * drawn, keys are read and time passes (game_wait).
 *
 * Game keys: everything goes to the game as the PC's BIOS would give it,
 * except Alt+Enter (full screen) and F11 (square pixels). Remake addition:
 * in the age quiz, X gives the right answer (quiz_cheat=0 in settings.txt
 * turns that off).
 *
 * Viewer keys:
 *        Left/Right  previous/next picture (or view)
 *        Tab         pictures <-> views
 *        Up/Down     previous/next loop (views)
 *        P           visual <-> priority screen
 *        M           next display mode (EGA, CGA RGB, CGA composite, Hercules)
 *        F9          square pixels on/off (default: 4:3 like a PC monitor)
 *        Alt+Enter   full screen
 *        O           choose the game folder again
 *        Esc         quit
 */
#include <SDL3/SDL.h>
#include <SDL3/SDL_main.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../core/resource.h"
#include "../core/drvtab.h"
#include "../core/picture.h"
#include "../core/view.h"
#include "../core/display.h"
#include "../core/files.h"
#include "../core/agi.h"
#include "../core/font.h"
#include "../core/render.h"
#include "../core/save.h"
#include "../core/cmds.h"
#include "../core/sound.h"
#include "../core/synth.h"
#ifndef __APPLE__
#include "icon.h"
#endif

#ifndef LSL_VERSION
#define LSL_VERSION "dev"
#endif

typedef struct {
    char game_dir[4096];
    char font[4096];                    /* an 8x8 ROM font file; empty = look for one */
    int mode;
    int square;
    int quiz_cheat;                     /* X answers an age-quiz question (default on) */
    int tandy;                          /* sound: 0 PC speaker (default), 1 Tandy sound chip */
    char saves[4096];                   /* drive C: of the save screens; empty = pref path/saves */
} settings;

static settings cfg;
static char settings_path[4096];

static agi_game game;
static drv_tables tables;
static int have_game;
static screen scr;
static uint8_t picbuf[PIC_W * PIC_H];

static int show_views, show_priority;
static int pic_no = 1, view_no = 0, loop_no = 0;
static char status[256];

static SDL_Window *win;
static SDL_Renderer *ren;
static SDL_Texture *tex;
static SDL_AtomicInt folder_chosen;
static char chosen_dir[4096];
static int app_quit;
static uint8_t font[256][8];

/* ---- settings ------------------------------------------------------- */

static void settings_load(void)
{
    char *pref = SDL_GetPrefPath("BrettHallen", "LSL1Remake");
    size_t len;
    char *txt, *line;
    cfg.mode = DM_EGA;
    cfg.quiz_cheat = 1;
    if (!pref)
        return;
    SDL_snprintf(settings_path, sizeof settings_path, "%ssettings.txt", pref);
    SDL_free(pref);
    txt = SDL_LoadFile(settings_path, &len);
    if (!txt)
        return;
    for (line = strtok(txt, "\r\n"); line; line = strtok(NULL, "\r\n")) {
        if (!strncmp(line, "game=", 5))
            SDL_strlcpy(cfg.game_dir, line + 5, sizeof cfg.game_dir);
        else if (!strncmp(line, "font=", 5))
            SDL_strlcpy(cfg.font, line + 5, sizeof cfg.font);
        else if (!strncmp(line, "mode=", 5))
            cfg.mode = atoi(line + 5) % DM_COUNT;
        else if (!strncmp(line, "quiz_cheat=", 11))
            cfg.quiz_cheat = atoi(line + 11) != 0;
        else if (!strncmp(line, "saves=", 6))
            SDL_strlcpy(cfg.saves, line + 6, sizeof cfg.saves);
        else if (!strncmp(line, "sound=", 6))
            cfg.tandy = atoi(line + 6) == 1;
        else if (!strncmp(line, "square=", 7))
            cfg.square = atoi(line + 7) != 0;
    }
    SDL_free(txt);
}

static void settings_save(void)
{
    char txt[12600];
    if (!settings_path[0])
        return;
    SDL_snprintf(txt, sizeof txt, "game=%s\nfont=%s\nmode=%d\nsound=%d\nsquare=%d\nquiz_cheat=%d\nsaves=%s\n",
                 cfg.game_dir, cfg.font, cfg.mode, cfg.tandy, cfg.square, cfg.quiz_cheat, cfg.saves);
    file_write(settings_path, txt, strlen(txt));
}

/* ---- game folder ---------------------------------------------------- */

/* The files the remake reads from the game folder. */
static const char *const GAME_FILES[] = {
    "LOGDIR", "PICDIR", "VIEWDIR", "SNDDIR", "VOL.0", "VOL.1", "VOL.2",
    "OBJECT", "WORDS.TOK", "AGIDATA.OVL", "HGC_FONT", NULL
};

/* Keep a copy of the game's files (and the ROM font) in the remake's own
 * folder (SDL's pref path, e.g. ~/Library/Application Support/...) and play
 * from that. macOS asks before an app reads ~/Documents, and asks again
 * after every rebuild, so this way it asks at most once, when the copy is
 * made. Returns 1 and the copy's folder in out, or 0 (then use src). */
static int private_copy(const char *src, char *out, size_t outlen)
{
    char *pref = SDL_GetPrefPath("BrettHallen", "LSL1Remake");
    char path[4200];
    int ok = 1;
    if (!pref)
        return 0;
    SDL_snprintf(out, outlen, "%sgame", pref);
    SDL_free(pref);
    if (!strcmp(src, out))
        return 1;                       /* already playing from the copy */
    if (!SDL_CreateDirectory(out))
        return 0;
    for (int i = 0; GAME_FILES[i] && ok; i++) {
        size_t len;
        uint8_t *d = file_read_ci(src, GAME_FILES[i], &len);
        if (!d)
            continue;                   /* game_open says if a needed one is missing */
        SDL_snprintf(path, sizeof path, "%s/%s", out, GAME_FILES[i]);
        ok = file_write(path, d, len) == 0;
        free(d);
    }
    if (ok && font_find(font, src)) {   /* the ROM font, if there is one near the game */
        SDL_snprintf(path, sizeof path, "%s/ibm-ega__8x8.bin", out);
        ok = file_write(path, font, sizeof font) == 0;
    }
    return ok;
}

static int try_game(const char *dir)
{
    char found[4096], copy[4096], err[256];
    if (game_find(dir, found, sizeof found) != 0)
        return 0;
    if (have_game)
        game_close(&game);
    have_game = 0;
    if (private_copy(found, copy, sizeof copy))
        SDL_strlcpy(found, copy, sizeof found);
    if (game_open(&game, found, err, sizeof err) || drv_tables_load(&tables, &game, err, sizeof err)) {
        SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "Leisure Suit Larry", err, win);
        return 0;
    }
    SDL_strlcpy(cfg.game_dir, found, sizeof cfg.game_dir);
    settings_save();
    have_game = 1;
    return 1;
}

static void SDLCALL folder_cb(void *ud, const char *const *list, int filter)
{
    (void)ud; (void)filter;
    if (list && list[0]) {
        SDL_strlcpy(chosen_dir, list[0], sizeof chosen_dir);
        SDL_SetAtomicInt(&folder_chosen, 1);
    } else if (!have_game) {
        SDL_SetAtomicInt(&folder_chosen, 2);   /* cancelled with no game: quit */
    }
}

static void ask_for_folder(void)
{
    SDL_ShowOpenFolderDialog(folder_cb, NULL, win, NULL, false);
}

/* ---- drawing -------------------------------------------------------- */

static void redraw(void)
{
    size_t len;
    const uint8_t *d;

    screen_init(&scr, (display_mode)cfg.mode);
    if (!have_game)
        return;
    picture_clear(picbuf);
    if (!show_views) {
        d = game_resource(&game, RES_PICTURE, pic_no, &len);
        if (d)
            picture_draw(picbuf, d, len, &tables);
        screen_put_picture(&scr, &tables, picbuf, show_priority);
        SDL_snprintf(status, sizeof status, "Picture %d%s - %s", pic_no,
                     show_priority ? " (priority)" : "", display_mode_name(cfg.mode));
    } else {
        agi_view v;
        static uint8_t cel[256 * 256], runs[256 * 256];
        uint8_t rgb_table[16];
        int c, x = 2;
        screen_put_picture(&scr, &tables, picbuf, 0);
        d = game_resource(&game, RES_VIEW, view_no, &len);
        if (d && view_parse(&v, d, len) == 0 && v.nloops > 0) {
            if (loop_no >= v.nloops)
                loop_no = v.nloops - 1;
            /* The CGA driver converts the whole view, loop by loop, so run
             * the earlier loops' cels through its table first. */
            memcpy(rgb_table, tables.cga_view_rgb, 16);
            for (int l = 0; l < loop_no; l++)
                for (c = 0; c < v.loop[l].ncels; c++)
                    rgb_table[v.loop[l].cel[c].key] = 0x44;
            for (c = 0; c < v.loop[loop_no].ncels; c++) {
                const view_cel *vc = &v.loop[loop_no].cel[c];
                view_decode_cel(&v, loop_no, c, cel, runs);
                screen_put_cel(&scr, &tables, cel, runs, vc->w, vc->h, vc->key, x, 2, rgb_table);
                x += vc->w + 2;
            }
            SDL_snprintf(status, sizeof status, "View %d loop %d/%d, %d cel(s) - %s", view_no, loop_no,
                         v.nloops - 1, v.loop[loop_no].ncels, display_mode_name(cfg.mode));
        } else {
            SDL_snprintf(status, sizeof status, "View %d is not in this game", view_no);
        }
    }
    screen_composite_filter(&scr);
    SDL_SetWindowTitle(win, status);
}

static void present(void)
{
    SDL_FRect dst;
    int ww, wh;
    float aspect, w, h;
    void *pixels;
    int pitch, x, y;

    if (tex && ((int)tex->w != scr.w || (int)tex->h != scr.h)) {
        SDL_DestroyTexture(tex);
        tex = NULL;
    }
    if (!tex) {
        tex = SDL_CreateTexture(ren, SDL_PIXELFORMAT_XRGB8888, SDL_TEXTUREACCESS_STREAMING, scr.w, scr.h);
        SDL_SetTextureScaleMode(tex, SDL_SCALEMODE_NEAREST);
    }
    if (SDL_LockTexture(tex, NULL, &pixels, &pitch)) {
        for (y = 0; y < scr.h; y++) {
            uint32_t *row = (uint32_t *)((uint8_t *)pixels + y * pitch);
            for (x = 0; x < scr.w; x++)
                row[x] = scr.palette[scr.pix[y * scr.w + x]];
        }
        SDL_UnlockTexture(tex);
    }

    SDL_GetCurrentRenderOutputSize(ren, &ww, &wh);
    aspect = cfg.square ? (float)scr.w / scr.h : 4.0f / 3.0f;
    w = (float)ww; h = w / aspect;
    if (h > wh) { h = (float)wh; w = h * aspect; }
    dst.x = (ww - w) / 2; dst.y = (wh - h) / 2; dst.w = w; dst.h = h;
    SDL_SetRenderDrawColor(ren, 0, 0, 0, 255);
    SDL_RenderClear(ren);
    SDL_RenderTexture(ren, tex, NULL, &dst);
    SDL_RenderPresent(ren);
}

/* Step to the next picture or view number that exists. */
static int step(res_kind k, int n, int dir)
{
    int i;
    for (i = 0; i < RES_MAX; i++) {
        n = (n + dir + RES_MAX) % RES_MAX;
        if (game.entry[k][n].present)
            return n;
    }
    return n;
}

static void key(SDL_Keycode k, SDL_Keymod mod)
{
    if (!have_game)
        return;
    switch (k) {
    case SDLK_LEFT:
    case SDLK_RIGHT: {
        int dir = k == SDLK_RIGHT ? 1 : -1;
        if (show_views) { view_no = step(RES_VIEW, view_no, dir); loop_no = 0; }
        else pic_no = step(RES_PICTURE, pic_no, dir);
        break;
    }
    case SDLK_UP: if (loop_no > 0) loop_no--; break;
    case SDLK_DOWN: loop_no++; break;
    case SDLK_TAB: show_views = !show_views; break;
    case SDLK_P: show_priority = !show_priority; break;
    case SDLK_M: cfg.mode = (cfg.mode + 1) % DM_COUNT; settings_save(); break;
    case SDLK_F9: cfg.square = !cfg.square; settings_save(); break;
    case SDLK_O: ask_for_folder(); break;
    case SDLK_RETURN:
        if (mod & SDL_KMOD_ALT)
            SDL_SetWindowFullscreen(win, !(SDL_GetWindowFlags(win) & SDL_WINDOW_FULLSCREEN));
        break;
    default: break;
    }
    redraw();
}

/* ---- the game ------------------------------------------------------ */

static uint16_t bios_keys[16];          /* the BIOS keyboard buffer: 15 keys */
static int nbios;
static int scroll_lock;           /* BIOS shift state bit 10h: Scroll Lock */
static int skip_text;                   /* the key went in as a BIOS code already */
static Uint64 next_tick;                /* when the next 60 Hz timer tick is due (ns) */

static void bios_push(uint16_t k)
{
    if (nbios < 15)
        bios_keys[nbios++] = k;         /* a full buffer beeps and drops the key */
}

/* PC/XT scan codes of the letter keys, for Alt and Ctrl combinations. */
static const uint8_t letter_scan[26] = {
    0x1E, 0x30, 0x2E, 0x20, 0x12, 0x21, 0x22, 0x23, 0x17, 0x24, 0x25, 0x26, 0x32,
    0x31, 0x18, 0x19, 0x10, 0x13, 0x1F, 0x14, 0x16, 0x2F, 0x11, 0x2D, 0x15, 0x2C
};

/* The BIOS word (scan code << 8 | ASCII) for a key that isn't plain text,
 * or 0. Plain characters come from SDL's text events. */
static uint16_t bios_word(const SDL_KeyboardEvent *k)
{
    int alt = (k->mod & SDL_KMOD_ALT) != 0, ctrl = (k->mod & SDL_KMOD_CTRL) != 0;
    int numlock = (k->mod & SDL_KMOD_NUM) != 0;
    switch (k->scancode) {
    case SDL_SCANCODE_UP: return 0x4800;
    case SDL_SCANCODE_DOWN: return 0x5000;
    case SDL_SCANCODE_LEFT: return 0x4B00;
    case SDL_SCANCODE_RIGHT: return 0x4D00;
    case SDL_SCANCODE_HOME: return 0x4700;
    case SDL_SCANCODE_END: return 0x4F00;
    case SDL_SCANCODE_PAGEUP: return 0x4900;
    case SDL_SCANCODE_PAGEDOWN: return 0x5100;
    case SDL_SCANCODE_INSERT: return 0x5200;
    case SDL_SCANCODE_DELETE: return 0x5300;
    case SDL_SCANCODE_RETURN:
    case SDL_SCANCODE_KP_ENTER: return 0x1C0D;
    case SDL_SCANCODE_ESCAPE: return 0x011B;
    case SDL_SCANCODE_BACKSPACE: return 0x0E08;
    case SDL_SCANCODE_TAB: return 0x0F09;
    default: break;
    }
    if (k->scancode >= SDL_SCANCODE_F1 && k->scancode <= SDL_SCANCODE_F10)
        return (uint16_t)((0x3B + (k->scancode - SDL_SCANCODE_F1)) << 8);
    /* The number pad with Num Lock off moves, as on the PC (5 = stop). */
    if (!numlock && k->scancode >= SDL_SCANCODE_KP_1 && k->scancode <= SDL_SCANCODE_KP_9) {
        static const uint16_t pad[9] = { 0x4F00, 0x5000, 0x5100, 0x4B00, 0x4C00, 0x4D00,
                                         0x4700, 0x4800, 0x4900 };
        return pad[k->scancode - SDL_SCANCODE_KP_1];
    }
    if (k->scancode >= SDL_SCANCODE_A && k->scancode <= SDL_SCANCODE_Z) {
        int i = k->scancode - SDL_SCANCODE_A;
        if (alt) return (uint16_t)(letter_scan[i] << 8);
        if (ctrl) return (uint16_t)((letter_scan[i] << 8) | (i + 1));
    }
    return 0;
}

/* The display the game should switch to (v26), and the order Alt+G
 * steps through: EGA, CGA RGB, CGA composite, Hercules. */
static int want_display = 3;
static int want_tandy;

static int next_display(int d)
{
    return d == 3 ? 1 : d == 1 ? 0 : d == 0 ? 2 : 3;
}

static display_mode display_to_mode(int d)
{
    return d == 0 ? DM_CGA_COMP : d == 1 ? DM_CGA_RGB : d == 2 ? DM_HERCULES : DM_EGA;
}

static int mode_to_display(int m)
{
    return m == DM_CGA_COMP ? 0 : m == DM_CGA_RGB ? 1 : m == DM_HERCULES ? 2 : 3;
}

static void set_game_title(int display)
{
    static const char *const names[4] = { "CGA composite", "CGA RGB", "Hercules", "EGA" };
    char title[160];
    SDL_snprintf(title, sizeof title, "Leisure Suit Larry in the Land of the Lounge Lizards - %s, %s",
                 names[display & 3], cfg.tandy ? "Tandy sound" : "PC speaker");
    SDL_SetWindowTitle(win, title);
}

static void game_events(void)
{
    SDL_Event e;
    while (SDL_PollEvent(&e)) {
        switch (e.type) {
        case SDL_EVENT_QUIT:
            app_quit = 1;
            G.quit = 1;
            break;
        case SDL_EVENT_KEY_DOWN: {
            skip_text = 0;
            if (e.key.key == SDLK_RETURN && (e.key.mod & SDL_KMOD_ALT)) {
                SDL_SetWindowFullscreen(win, !(SDL_GetWindowFlags(win) & SDL_WINDOW_FULLSCREEN));
                skip_text = 1;
                break;
            }
            if (e.key.scancode == SDL_SCANCODE_F11) {
                cfg.square = !cfg.square;
                settings_save();
                break;
            }
            /* Remake addition: Alt+G (Option+G) steps to the next display
             * (EGA, CGA RGB, CGA composite, Hercules).
             * The game itself doesn't use Alt+G. It takes effect before the
             * next cycle (see play_game). */
            if (e.key.key == SDLK_G && (e.key.mod & SDL_KMOD_ALT) && !(e.key.mod & SDL_KMOD_CTRL)) {
                skip_text = 1;
                if (e.key.repeat) break;            /* held down: one step only */
                want_display = next_display(want_display);
                if (want_display == 2 && !file_exists_ci(game.dir, "HGC_FONT"))
                    want_display = next_display(want_display);     /* no Hercules letters */
                break;
            }
            /* Remake addition: Alt+S (Option+S) switches between an IBM PC
             * (PC speaker) and a Tandy 1000 (its 3-voice sound chip and the
             * Tandy's keys), with any display. The game doesn't use Alt+S. */
            if (e.key.key == SDLK_S && (e.key.mod & SDL_KMOD_ALT) && !(e.key.mod & SDL_KMOD_CTRL)) {
                skip_text = 1;
                if (!e.key.repeat) want_tandy = !want_tandy;
                break;
            }
            /* Scroll Lock opens and closes the game's trace window in debug
             * mode (the BIOS keeps it as a toggle; the game reads it, see
             * core/trace.c). Remake addition: Alt+T (Option+T) does the
             * same, for keyboards without Scroll Lock, like a Mac's. The
             * game doesn't use Alt+T. */
            if (e.key.scancode == SDL_SCANCODE_SCROLLLOCK ||
                (e.key.key == SDLK_T && (e.key.mod & SDL_KMOD_ALT) && !(e.key.mod & SDL_KMOD_CTRL))) {
                skip_text = 1;
                if (!e.key.repeat) scroll_lock ^= 0x10;
                break;
            }
            uint16_t w = bios_word(&e.key);
            if (w) {
                bios_push(w);
                skip_text = 1;
            }
            break;
        }
        case SDL_EVENT_TEXT_INPUT:
            if (skip_text) {
                skip_text = 0;
                break;
            }
            for (const unsigned char *t = (const unsigned char *)e.text.text; *t; t++)
                if (*t >= 32 && *t < 127)
                    bios_push(*t);      /* non-ASCII (UTF-8) characters aren't on a PC keyboard */
            break;
        default:
            break;
        }
    }
}

static int h_key_ready(void *ud) { (void)ud; return nbios > 0; }
static int h_shift_state(void *ud) { (void)ud; return scroll_lock; }

static int h_key_read(void *ud)
{
    (void)ud;
    if (!nbios) return 0;
    int k = bios_keys[0];
    memmove(bios_keys, bios_keys + 1, (size_t)--nbios * sizeof bios_keys[0]);
    return k;
}

static uint16_t h_bios_ticks(void *ud)
{
    (void)ud;
    return (uint16_t)(SDL_GetTicks() * 182 / 10000);   /* 18.2 ticks a second */
}

/* ---- sound ----
 * The player (sound.c) writes to the pretend hardware from the 60 Hz tick;
 * synth.c turns that into samples, one tick's worth (1/60 s) after each
 * tick, so sound keeps time with the game. */
#define AUDIO_RATE 44100
#define TICK_SAMPLES (AUDIO_RATE / 60)
static SDL_AudioStream *audio;

static void h_sound(void *ud, int what, int value)
{
    (void)ud;
    if (what == SOUND_CHIP) synth_chip(value);
    else if (what == SOUND_SPEAKER) synth_speaker(value);
    else synth_speaker(-1);
}

static void audio_open(void)
{
    SDL_AudioSpec spec = { SDL_AUDIO_S16, 1, AUDIO_RATE };
    synth_init(AUDIO_RATE);
    if (!SDL_InitSubSystem(SDL_INIT_AUDIO)) {
        fprintf(stderr, "lsl1: no sound: %s\n", SDL_GetError());
        return;
    }
    audio = SDL_OpenAudioDeviceStream(SDL_AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, NULL, NULL);
    if (!audio) {
        fprintf(stderr, "lsl1: no sound: %s\n", SDL_GetError());
        return;
    }
    SDL_ResumeAudioStreamDevice(audio);
}

/* One tick of sound. Kept between 2 and 6 ticks ahead of the speakers:
 * less and it would break up, more and it would lag. */
static void audio_tick(void)
{
    int16_t buf[TICK_SAMPLES];
    if (!audio) return;
    int queued = SDL_GetAudioStreamQueued(audio) / (int)sizeof(int16_t);
    if (queued > 6 * TICK_SAMPLES) {
        synth_render(buf, TICK_SAMPLES);     /* (keep the waves going, drop the samples) */
        return;
    }
    do {
        synth_render(buf, TICK_SAMPLES);
        SDL_PutAudioStreamData(audio, buf, sizeof buf);
        queued += TICK_SAMPLES;
    } while (queued < 2 * TICK_SAMPLES);
}

/* The original waits for its timer here; so do we, drawing the screen and
 * reading keys while we wait. One call = one 60 Hz tick. The game's time
 * follows the clock, not the drawing: if drawing or the window system made
 * us late (a slow present, a window drag), we skip drawing until we have
 * caught up, so the game doesn't slow down. */
static void game_wait(void *ud, int busy)
{
    const Uint64 period = 1000000000 / 60;
    (void)ud; (void)busy;
    game_events();
    Uint64 now = SDL_GetTicksNS();
    if (!next_tick || now > next_tick + 250000000)  /* first time, or far behind: start again */
        next_tick = now;
    if (now < next_tick + period) {                  /* on time: show the screen */
        render_game(&scr, (const uint8_t (*)[8])font);
        present();
        now = SDL_GetTicksNS();
    }
    next_tick += period;
    if (next_tick > now)
        SDL_DelayPrecise(next_tick - now);
    agi_tick60();
    audio_tick();
}

static void run_game(void)
{
    char err[256];
    agi_host host = { h_key_ready, h_key_read, h_bios_ticks, game_wait, h_sound, NULL, h_shift_state, NULL };
    audio_open();

    /* The PC's ROM font: the file in settings, else one near the game
     * folder, else the one that comes with the remake (next to the program,
     * or in the Mac app's Resources), else the stand-in. */
    const char *base = SDL_GetBasePath();
    if (!(cfg.font[0] && font_load(font, cfg.font)) && !font_find(font, game.dir) &&
        !(base && font_find(font, base)))
        font_fallback(font);
    SDL_SetRenderVSync(ren, 0);         /* game_wait keeps the time */
    /* The display the game starts with (v26), picked with M in the viewer,
     * Alt+G in the game or mode= in the settings. Hercules needs HGC_FONT
     * from the game folder; without it the game plays as EGA. */
    int display = mode_to_display(cfg.mode);
    if (display == 2 && !file_exists_ci(game.dir, "HGC_FONT"))
        display = 3;
    agi_start_machine = cfg.tandy ? 2 : 0;
    want_display = display;
    set_game_title(display);
    SDL_StartTextInput(win);
    /* Saved games: the folder that stands for the original's drive C:
     * (the save screens start at its top, C:\). */
    if (cfg.saves[0]) {
        save_set_folder(cfg.saves);
    } else {
        char *pref = SDL_GetPrefPath("BrettHallen", "LSL1Remake");
        char dir[4200];
        SDL_snprintf(dir, sizeof dir, "%ssaves", pref ? pref : "");
        SDL_free(pref);
        save_set_folder(dir);
    }
    if (!agi_init(&game, &host, display, err, sizeof err)) {
        fprintf(stderr, "lsl1: %s\n", err);
        SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_ERROR, "Leisure Suit Larry", err, win);
        return;
    }
    G.quiz_cheat = cfg.quiz_cheat;
    G.extra_credit = 1;
    want_tandy = cfg.tandy;
    synth_set_tandy(cfg.tandy);
    while (!G.quit && !G.error[0]) {
        if (want_tandy != (G.machine == 2) && !G.text_mode) {
            /* A tune that is playing stops (its flag is set, as when sound
             * is turned off). */
            game_set_machine(want_tandy ? 2 : 0);
            cfg.tandy = want_tandy;
            synth_set_tandy(cfg.tandy);
            settings_save();
            set_game_title(G.display_type);
        }
        if (want_display != G.display_type && !G.text_mode) {
            game_set_display(want_display);
            want_display = G.display_type;      /* (stays put if HGC_FONT is missing) */
            cfg.mode = display_to_mode(G.display_type);
            settings_save();
            set_game_title(G.display_type);
        }
        int before = G.display_type;
        agi_cycle();
        if (G.display_type != before) {         /* the game's own Ctrl-R (toggle.monitor) */
            want_display = G.display_type;
            cfg.mode = display_to_mode(G.display_type);
            settings_save();
            set_game_title(G.display_type);
        }
    }
    if (G.error[0] && !app_quit) {
        char msg[400];
        fprintf(stderr, "lsl1: stopped: %s\n", G.error);
        SDL_snprintf(msg, sizeof msg, "The remake can't go on from here yet: %s.\n\n"
                     "(This part of the interpreter is still to be written.)", G.error);
        SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_INFORMATION, "Leisure Suit Larry", msg, win);
    }
}

int main(int argc, char **argv)
{
    int running = 1, viewer = 0;
    const char *dir_arg = NULL;

    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--version")) {
            printf("Leisure Suit Larry 1 remake %s\n", LSL_VERSION);
            return 0;
        }
        if (!strcmp(argv[i], "--viewer")) viewer = 1;
        else dir_arg = argv[i];
    }

    if (!SDL_Init(SDL_INIT_VIDEO)) {
        fprintf(stderr, "SDL_Init: %s\n", SDL_GetError());
        return 1;
    }
    settings_load();
    if (!SDL_CreateWindowAndRenderer("Leisure Suit Larry", 960, 720, SDL_WINDOW_RESIZABLE, &win, &ren)) {
        fprintf(stderr, "window: %s\n", SDL_GetError());
        return 1;
    }
    SDL_SetRenderVSync(ren, 1);
#ifndef __APPLE__
    {   /* the window icon (a Mac takes the app's own) */
        SDL_Surface *ic = SDL_CreateSurfaceFrom(64, 64, SDL_PIXELFORMAT_RGBA32, (void *)icon_rgba, 64 * 4);
        if (ic) { SDL_SetWindowIcon(win, ic); SDL_DestroySurface(ic); }
    }
#endif

    /* The game folder: the command line, then the saved one, then ask. */
    if (!(dir_arg && try_game(dir_arg)) && !(cfg.game_dir[0] && try_game(cfg.game_dir))) {
        SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_INFORMATION, "Leisure Suit Larry",
                                 "Please choose the folder that holds your copy of "
                                 "Leisure Suit Larry in the Land of the Lounge Lizards (1987).", win);
        ask_for_folder();
    }
    if (!viewer) {
        /* Wait for a game folder, then play. */
        while (!have_game && !app_quit) {
            SDL_Event e;
            int chosen = SDL_GetAtomicInt(&folder_chosen);
            if (chosen == 2) break;
            if (chosen) {
                SDL_SetAtomicInt(&folder_chosen, 0);
                if (!try_game(chosen_dir)) {
                    SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_WARNING, "Leisure Suit Larry",
                                             "That folder doesn't hold the game files (LOGDIR, VOL.0, AGIDATA.OVL...). "
                                             "Please try again.", win);
                    ask_for_folder();
                }
            }
            while (SDL_PollEvent(&e))
                if (e.type == SDL_EVENT_QUIT) app_quit = 1;
            screen_init(&scr, DM_EGA);
            present();
            SDL_Delay(15);
        }
        if (have_game && !app_quit)
            run_game();
        running = 0;
    } else {
        redraw();
    }

    while (running) {
        SDL_Event e;
        int chosen = SDL_GetAtomicInt(&folder_chosen);
        if (chosen) {
            SDL_SetAtomicInt(&folder_chosen, 0);
            if (chosen == 2)
                break;
            if (!try_game(chosen_dir)) {
                SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_WARNING, "Leisure Suit Larry",
                                         "That folder doesn't hold the game files (LOGDIR, VOL.0, AGIDATA.OVL...). "
                                         "Please try again.", win);
                ask_for_folder();
            }
            redraw();
        }
        while (SDL_PollEvent(&e)) {
            if (e.type == SDL_EVENT_QUIT)
                running = 0;
            else if (e.type == SDL_EVENT_KEY_DOWN) {
                if (e.key.key == SDLK_ESCAPE)
                    running = 0;
                else
                    key(e.key.key, e.key.mod);
            }
        }
        present();
    }

    if (have_game)
        game_close(&game);
    SDL_DestroyTexture(tex);
    SDL_DestroyRenderer(ren);
    SDL_DestroyWindow(win);
    SDL_Quit();
    return 0;
}
