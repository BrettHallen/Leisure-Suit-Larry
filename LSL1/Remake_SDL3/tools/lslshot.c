/* lslshot - headless screenshots from the remake's display code.
 *
 * Used by test/check_graphics.py to compare the remake with the Python
 * extractor (which was checked against the real interpreter in DOSBox).
 *
 *   lslshot GAME_DIR pic N MODE [priority] OUT.ppm
 *       the picture area only, as a binary PPM
 *   lslshot GAME_DIR view N MODE OUT.bin
 *       every cel of the view in loop order: "LSLV", count, then per cel
 *       u16 width, u16 height (screen dots) and w*h 0xRRGGBB words
 *       (0xFF000000 where nothing is drawn), all little-endian
 * MODE: ega, cga_rgb, cga_comp, hercules
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "../src/core/resource.h"
#include "../src/core/drvtab.h"
#include "../src/core/picture.h"
#include "../src/core/view.h"
#include "../src/core/display.h"

#define EMPTY 255

static screen scr;

static int parse_mode(const char *m)
{
    if (!strcmp(m, "ega")) return DM_EGA;
    if (!strcmp(m, "cga_rgb")) return DM_CGA_RGB;
    if (!strcmp(m, "cga_comp")) return DM_CGA_COMP;
    if (!strcmp(m, "hercules")) return DM_HERCULES;
    return -1;
}

static void put32(FILE *f, uint32_t v)
{
    fputc(v & 0xFF, f); fputc((v >> 8) & 0xFF, f); fputc((v >> 16) & 0xFF, f); fputc(v >> 24, f);
}

int main(int argc, char **argv)
{
    agi_game g;
    drv_tables t;
    char err[256];
    int mode, num;

    if (argc < 6) {
        fprintf(stderr, "usage: lslshot GAME_DIR pic|view N MODE [priority] OUT\n");
        return 2;
    }
    if (game_open(&g, argv[1], err, sizeof err) || drv_tables_load(&t, &g, err, sizeof err)) {
        fprintf(stderr, "lslshot: %s\n", err);
        return 1;
    }
    num = atoi(argv[3]);
    mode = parse_mode(argv[4]);
    if (mode < 0) {
        fprintf(stderr, "lslshot: unknown mode %s\n", argv[4]);
        return 2;
    }
    screen_init(&scr, (display_mode)mode);

    if (!strcmp(argv[2], "pic")) {
        static uint8_t buf[PIC_W * PIC_H];
        int which = argc > 6 && !strcmp(argv[5], "priority");
        const char *out = argv[argc - 1];
        size_t len;
        const uint8_t *d = game_resource(&g, RES_PICTURE, num, &len);
        int w = PIC_W * scr.scale_x, h = PIC_H * scr.scale_y, x, y;
        FILE *f;
        if (!d) {
            fprintf(stderr, "lslshot: no picture %d\n", num);
            return 1;
        }
        picture_clear(buf);
        picture_draw(buf, d, len, &t);
        screen_put_picture(&scr, &t, buf, which);
        if (!(f = fopen(out, "wb")))
            return 1;
        fprintf(f, "P6\n%d %d\n255\n", w, h);
        for (y = 0; y < h; y++)
            for (x = 0; x < w; x++) {
                uint32_t c = scr.palette[scr.pix[(scr.pic_y + y) * scr.w + scr.pic_x + x] & 15];
                fputc(c >> 16, f); fputc((c >> 8) & 0xFF, f); fputc(c & 0xFF, f);
            }
        fclose(f);
        return 0;
    }

    if (!strcmp(argv[2], "view")) {
        agi_view v;
        size_t len;
        const uint8_t *d = game_resource(&g, RES_VIEW, num, &len);
        uint8_t rgb_table[16];
        static uint8_t cel[256 * 256], runs[256 * 256];
        int l, c, total = 0;
        FILE *f;
        if (!d || view_parse(&v, d, len)) {
            fprintf(stderr, "lslshot: no view %d\n", num);
            return 1;
        }
        for (l = 0; l < v.nloops; l++)
            total += v.loop[l].ncels;
        memcpy(rgb_table, t.cga_view_rgb, 16);
        if (!(f = fopen(argv[5], "wb")))
            return 1;
        fwrite("LSLV", 1, 4, f);
        put32(f, (uint32_t)total);
        for (l = 0; l < v.nloops; l++) {
            for (c = 0; c < v.loop[l].ncels; c++) {
                const view_cel *vc = &v.loop[l].cel[c];
                int w = vc->w * scr.scale_x, h = vc->h * scr.scale_y, x, y;
                view_decode_cel(&v, l, c, cel, runs);
                memset(scr.pix, EMPTY, sizeof scr.pix);
                screen_put_cel(&scr, &t, cel, runs, vc->w, vc->h, vc->key, 0, 0, rgb_table);
                fputc(w & 0xFF, f); fputc(w >> 8, f); fputc(h & 0xFF, f); fputc(h >> 8, f);
                for (y = 0; y < h; y++)
                    for (x = 0; x < w; x++) {
                        int sx = scr.pic_x + x, sy = scr.pic_y + y;
                        uint8_t p = (sx < scr.w && sy < scr.h) ? scr.pix[sy * scr.w + sx] : EMPTY;
                        put32(f, p == EMPTY ? 0xFF000000u : scr.palette[p & 15]);
                    }
            }
        }
        fclose(f);
        return 0;
    }
    fprintf(stderr, "lslshot: say pic or view\n");
    return 2;
}
