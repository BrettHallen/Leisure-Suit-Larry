/* herc.c - the Hercules screen buffer (see herc.h). */
#include "herc.h"

#include "agi.h"

int herc_on(void) { return G.display_type == 2; }

void herc_convert(void)
{
    if (!herc_on())
        return;
    for (int y = 0; y < PIC_H; y++) {
        int ph = (y & 3) * 2;
        for (int b = 0; b < HERC_BPL; b++) {
            uint8_t p0 = G.pic[y * PIC_W + b * 2], p1 = G.pic[y * PIC_W + b * 2 + 1];
            int c0 = G.show_priority ? p0 >> 4 : p0 & 15;
            int c1 = G.show_priority ? p1 >> 4 : p1 & 15;
            for (int line = 0; line < 2; line++) {
                /* left pixel: high nibble of its pattern, right: low */
                uint8_t a = G.tables.herc[c0][ph + line], c = G.tables.herc[c1][ph + line];
                G.herc[(y * 2 + line) * HERC_BPL + b] = (uint8_t)((a & 0xF0) | (c & 0x0F));
            }
        }
    }
}

void herc_sprite_pixel(int x, int y, int c, int run_i, int phase)
{
    if (!herc_on() || x < 0 || y < 0 || x >= PIC_W || y >= PIC_H)
        return;
    int ph = (phase & 3) * 2;
    for (int line = 0; line < 2; line++) {
        uint8_t p = G.tables.herc[c & 15][ph + line];
        /* the run's first pixel gets the pattern's high nibble, the next
         * the low one, and so on, wherever the run starts (9E8Eh rotates
         * the pattern for a run that starts on an odd column) */
        uint8_t nib = (run_i & 1) ? (p & 0x0F) : (p >> 4);
        uint8_t *o = &G.herc[(y * 2 + line) * HERC_BPL + x / 2];
        *o = (x & 1) ? (uint8_t)((*o & 0xF0) | nib) : (uint8_t)((*o & 0x0F) | (nib << 4));
    }
}

static int bytes_wide(int x, int w) { return ((x & 1) + w + 1) >> 1; }

int herc_save_size(int x, int w, int h)
{
    return herc_on() ? bytes_wide(x, w) * 2 * h : 0;
}

void herc_save(uint8_t *dst, int x, int y, int w, int h)
{
    if (!herc_on()) return;
    int n = bytes_wide(x, w);
    for (int r = 0; r < h; r++)
        for (int line = 0; line < 2; line++)
            for (int i = 0; i < n; i++) {
                int row = (uint8_t)(y + r), b = ((uint8_t)x >> 1) + i;
                int o = (row * 2 + line) * HERC_BPL + b;
                *dst++ = (o >= 0 && o < HERC_SIZE) ? G.herc[o] : 0;
            }
}

void herc_restore(const uint8_t *src, int x, int y, int w, int h)
{
    if (!herc_on()) return;
    int n = bytes_wide(x, w);
    for (int r = 0; r < h; r++)
        for (int line = 0; line < 2; line++)
            for (int i = 0; i < n; i++) {
                int row = (uint8_t)(y + r), b = ((uint8_t)x >> 1) + i;
                int o = (row * 2 + line) * HERC_BPL + b;
                uint8_t v = *src++;
                if (o >= 0 && o < HERC_SIZE) G.herc[o] = v;
            }
}
