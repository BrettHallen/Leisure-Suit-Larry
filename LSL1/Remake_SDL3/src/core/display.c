/* display.c - the display drivers (see display.h). */
#include "display.h"

#include <math.h>
#include <string.h>

/* The 16 standard RGBI colours (hardware, not game data). */
static const uint32_t EGA_RGB[16] = {
    0x000000, 0x0000AA, 0x00AA00, 0x00AAAA, 0xAA0000, 0xAA00AA, 0xAA5500, 0xAAAAAA,
    0x555555, 0x5555FF, 0x55FF55, 0x55FFFF, 0xFF5555, 0xFF55FF, 0xFFFF55, 0xFFFFFF
};

/* Composite artifact colours, worked out the way DOSBox 0.74 does it
 * (update_cga16_color, vga_other.cpp) for the mode CGA_GRAF.OVL sets up
 * (port 3D9h = 27h: all three base colours, hue 35 degrees). nib is the
 * 4-dot pattern (left dot = bit 3), lum the number of lit dots (0-4) in
 * the 4 dots around the one being drawn. Real monitors differed a little. */
static uint32_t composite_rgb(int nib, int lum)
{
    double I = ((nib >> 3) & 1) - ((nib >> 1) & 1);
    double Q = ((nib >> 2) & 1) - (nib & 1);
    double Y = lum / 4.0, h = 35.0 * 0.017453239;
    double pi = I / 3.0, pq = Q / 3.0;
    I = pi * cos(h) + pq * sin(h);
    Q = pq * cos(h) - pi * sin(h);
    double c[3] = { Y + 0.956 * I + 0.621 * Q, Y - 0.272 * I - 0.647 * Q, Y - 1.105 * I + 1.702 * Q };
    uint32_t rgb = 0;
    for (int k = 0; k < 3; k++) {
        double v = c[k] < 0.0 ? 0.0 : c[k] > 1.0 ? 1.0 : c[k];
        rgb = (rgb << 8) | (uint32_t)(uint8_t)(v * 0xA8);
    }
    return rgb;
}


const char *display_mode_name(display_mode m)
{
    switch (m) {
    case DM_EGA: return "EGA";
    case DM_CGA_RGB: return "CGA (RGB monitor)";
    case DM_CGA_COMP: return "CGA (composite monitor)";
    case DM_HERCULES: return "Hercules";
    default: return "?";
    }
}

void screen_init(screen *s, display_mode m)
{
    int i;
    memset(s->palette, 0, sizeof s->palette);
    s->mode = m;
    switch (m) {
    case DM_CGA_RGB:
        /* CGA_GRAF.OVL with -r: background blue, palette 0 */
        s->w = 320; s->h = 200; s->pic_x = 0; s->pic_y = 8; s->scale_x = 2; s->scale_y = 1;
        s->palette[0] = EGA_RGB[1]; s->palette[1] = EGA_RGB[2];
        s->palette[2] = EGA_RGB[4]; s->palette[3] = EGA_RGB[6];
        break;
    case DM_CGA_COMP:
        s->w = 640; s->h = 200; s->pic_x = 0; s->pic_y = 8; s->scale_x = 4; s->scale_y = 1;
        /* 0-15: one flat colour per 4-dot group; 16 + lum * 16 + nib: one dot
         * after screen_composite_filter */
        for (i = 0; i < 16; i++) {
            int lum = (i & 1) + ((i >> 1) & 1) + ((i >> 2) & 1) + ((i >> 3) & 1);
            s->palette[i] = composite_rgb(i, lum);
            for (int j = 0; j <= 4; j++)
                s->palette[16 + j * 16 + i] = composite_rgb(i, j);
        }
        break;
    case DM_HERCULES:
        s->w = 720; s->h = 348; s->pic_x = 40; s->pic_y = 12; s->scale_x = 4; s->scale_y = 2;
        s->palette[1] = 0xFFFFFF;  /* white; real monitors were green or amber */
        break;
    default:
        s->mode = DM_EGA;
        s->w = 320; s->h = 200; s->pic_x = 0; s->pic_y = 8; s->scale_x = 2; s->scale_y = 1;
        for (i = 0; i < 16; i++) s->palette[i] = EGA_RGB[i];
        break;
    }
    memset(s->pix, 0, sizeof s->pix);
}

static void herc_dots(screen *s, int sx, int sy, unsigned nib)
{
    uint8_t *o = &s->pix[sy * s->w + sx];
    o[0] = (nib >> 3) & 1; o[1] = (nib >> 2) & 1; o[2] = (nib >> 1) & 1; o[3] = nib & 1;
}

void screen_put_picture(screen *s, const drv_tables *t, const uint8_t buf[PIC_W * PIC_H], int which)
{
    int x, y;
    for (y = 0; y < PIC_H; y++) {
        for (x = 0; x < PIC_W; x++) {
            uint8_t b = buf[y * PIC_W + x];
            int c = which ? (b >> 4) : (b & 0x0F);
            int sx = s->pic_x + x * s->scale_x, sy = s->pic_y + y * s->scale_y;
            uint8_t *o = &s->pix[sy * s->w + sx];
            switch (s->mode) {
            case DM_CGA_RGB: {
                /* CGA_GRAF 01F1h: odd rows use table byte 1, even rows byte 2
                 * (picture dither, AGI 5457h). A code is two 2-bit pixels. */
                int n = t->cga_pic[c][(y & 1) ? 1 : 2];
                o[0] = (n >> 2) & 3; o[1] = n & 3;
                break;
            }
            case DM_CGA_COMP: {
                int n = t->cga_pic[c][0] & 0x0F;
                o[0] = o[1] = o[2] = o[3] = (uint8_t)n;
                break;
            }
            case DM_HERCULES: {
                /* HGC_GRAF 0099h: pattern byte = table[colour][(row & 3) * 2 + line];
                 * even columns use the high nibble. */
                int ph = (y & 3) * 2, line;
                for (line = 0; line < 2; line++) {
                    uint8_t p = t->herc[c][ph + line];
                    herc_dots(s, sx, sy + line, (x & 1) ? (p & 0x0F) : (p >> 4));
                }
                break;
            }
            default:
                o[0] = o[1] = (uint8_t)c;
                break;
            }
        }
    }
}

void screen_put_cel(screen *s, const drv_tables *t, const uint8_t *cel, const uint8_t *run_pos,
                    int w, int h, int key, int x0, int y0, uint8_t cga_rgb_table[16])
{
    int x, y;

    if (s->mode == DM_HERCULES) {
        /* HGC_OBJS 00DFh draws straight to the screen. The row phase counts
         * down from the cel height, and every run starts on the high nibble. */
        for (y = 0; y < h; y++) {
            int ph = ((h - y) & 3) * 2;
            for (x = 0; x < w; x++) {
                int c = cel[y * w + x], line, run_i = run_pos[y * w + x];
                if (c != key && x0 + x < PIC_W && y0 + y < PIC_H) {
                    for (line = 0; line < 2; line++) {
                        uint8_t p = t->herc[c][ph + line];
                        herc_dots(s, s->pic_x + (x0 + x) * 4, s->pic_y + (y0 + y) * 2 + line,
                                  (run_i & 1) ? (p & 0x0F) : (p >> 4));
                    }
                }
            }
        }
        return;
    }

    if (s->mode == DM_CGA_RGB)
        cga_rgb_table[key] = 0x44;   /* CGA_GRAF 0037h: the change stays for later cels */

    for (y = 0; y < h; y++) {
        for (x = 0; x < w; x++) {
            int c = cel[y * w + x];
            int sx, sy;
            uint8_t *o;
            if (x0 + x >= PIC_W || y0 + y >= PIC_H)
                continue;
            sx = s->pic_x + (x0 + x) * s->scale_x;
            sy = s->pic_y + (y0 + y) * s->scale_y;
            o = &s->pix[sy * s->w + sx];
            if (s->mode == DM_CGA_RGB) {
                int n = cga_rgb_table[c] & 0x0F;
                if (n == (cga_rgb_table[key] & 0x0F))
                    continue;
                o[0] = (n >> 2) & 3; o[1] = n & 3;
            } else if (s->mode == DM_CGA_COMP) {
                int n = t->cga_view_comp[c] & 0x0F;
                if (n == (t->cga_view_comp[key] & 0x0F))
                    continue;
                o[0] = o[1] = o[2] = o[3] = (uint8_t)n;
            } else {
                if (c == key)
                    continue;
                o[0] = o[1] = (uint8_t)c;
            }
        }
    }
}

void screen_composite_filter(screen *s)
{
    static uint8_t bit[SCREEN_MAX_W + 3];
    if (s->mode != DM_CGA_COMP)
        return;
    for (int y = 0; y < s->h; y++) {
        uint8_t *row = &s->pix[y * s->w];
        /* bit[x + 2] is dot x; the dots off either end count as 0 */
        memset(bit, 0, sizeof bit);
        for (int x = 0; x < s->w; x++)
            bit[x + 2] = (row[x & ~3] >> (3 - (x & 3))) & 1;
        for (int x = 0; x < s->w; x++) {
            int lum = bit[x] + bit[x + 1] + bit[x + 2] + bit[x + 3];
            row[x] = (uint8_t)(16 + lum * 16 + (row[x & ~3] & 15));
        }
    }
}
