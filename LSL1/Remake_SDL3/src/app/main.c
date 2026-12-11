/* main.c - Leisure Suit Larry 1 desktop remake, first milestone: a viewer.
 *
 * Shows the pictures and views from the owner's own game files in each of
 * the original display modes. The interpreter comes next (see PLAN.md).
 *
 * Keys:  Left/Right  previous/next picture (or view)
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

typedef struct {
    char game_dir[4096];
    int mode;
    int square;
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

/* ---- settings ------------------------------------------------------- */

static void settings_load(void)
{
    char *pref = SDL_GetPrefPath("BrettHallen", "LSL1Remake");
    size_t len;
    char *txt, *line;
    cfg.mode = DM_EGA;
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
        else if (!strncmp(line, "mode=", 5))
            cfg.mode = atoi(line + 5) % DM_COUNT;
        else if (!strncmp(line, "square=", 7))
            cfg.square = atoi(line + 7) != 0;
    }
    SDL_free(txt);
}

static void settings_save(void)
{
    char txt[4200];
    if (!settings_path[0])
        return;
    SDL_snprintf(txt, sizeof txt, "game=%s\nmode=%d\nsquare=%d\n", cfg.game_dir, cfg.mode, cfg.square);
    file_write(settings_path, txt, strlen(txt));
}

/* ---- game folder ---------------------------------------------------- */

static int try_game(const char *dir)
{
    char found[4096], err[256];
    if (game_find(dir, found, sizeof found) != 0)
        return 0;
    if (have_game)
        game_close(&game);
    have_game = 0;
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
                row[x] = scr.palette[scr.pix[y * scr.w + x] & 15];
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

int main(int argc, char **argv)
{
    int running = 1;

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

    /* The game folder: the command line, then the saved one, then ask. */
    if (!(argc > 1 && try_game(argv[1])) && !(cfg.game_dir[0] && try_game(cfg.game_dir))) {
        SDL_ShowSimpleMessageBox(SDL_MESSAGEBOX_INFORMATION, "Leisure Suit Larry",
                                 "Please choose the folder that holds your copy of "
                                 "Leisure Suit Larry in the Land of the Lounge Lizards (1987).", win);
        ask_for_folder();
    }
    redraw();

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
