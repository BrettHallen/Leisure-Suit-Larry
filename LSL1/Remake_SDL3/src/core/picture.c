/* picture.c - AGI picture drawing (see picture.h).
 *
 * Command bytes are F0-FF; anything below F0 is a parameter. The drawing
 * rules (line stepping, fill test, pen shapes and splatter) follow the
 * original interpreter; Original_IBM/docs/GRAPHICS.md has the details and
 * tools/extract_graphics.py the Python version this was checked against.
 */
#include "picture.h"

#include <stdlib.h>
#include <string.h>

typedef struct {
    uint8_t *buf;
    const uint8_t *d;
    size_t len, pos;
    const drv_tables *t;
    int vis_on, pri_on;
    uint8_t vis_col, pri_col;
    uint8_t vis_even;               /* DS:1364: the colour on even rows (CGA RGB dithers) */
    int cga;                        /* 0 none, 1 composite, 2 RGB */
    uint8_t pat_code, pat_num;
} pic_state;

void picture_clear(uint8_t buf[PIC_W * PIC_H])
{
    memset(buf, 0x4F, PIC_W * PIC_H);
}

/* ---- data stream ---------------------------------------------------- */

static int next_byte(pic_state *s)
{
    int b = s->pos < s->len ? s->d[s->pos] : 0xFF;
    s->pos++;
    return b;
}

/* Next byte if it is a parameter (< F0), else -1 and leave it. */
static int param(pic_state *s)
{
    int b = next_byte(s);
    if (b >= 0xF0) {
        s->pos--;
        return -1;
    }
    return b;
}

static int coords(pic_state *s, int *x, int *y)
{
    if ((*x = param(s)) < 0)
        return 0;
    if ((*y = param(s)) < 0)
        return 0;
    return 1;
}

/* ---- pixels (picture plot, AGI 5431h) -------------------------------- */

static void plot(pic_state *s, int x, int y)
{
    uint8_t *p;
    if (x < 0 || x >= PIC_W || y < 0 || y >= PIC_H)
        return;
    p = &s->buf[y * PIC_W + x];
    if (s->vis_on)
        *p = (uint8_t)((*p & 0xF0) | ((y & 1) ? s->vis_col : s->vis_even));   /* AGI 5257h */
    if (s->pri_on)
        *p = (uint8_t)((*p & 0x0F) | (s->pri_col << 4));
}

static int clampi(int v, int lo, int hi) { return v < lo ? lo : v > hi ? hi : v; }

/* The interpreter's own line stepping: not quite textbook Bresenham. */
static void line(pic_state *s, int x1, int y1, int x2, int y2)
{
    int sx, sy, dx, dy, n, det, ex, ey, x, y;

    x1 = clampi(x1, 0, PIC_W - 1); x2 = clampi(x2, 0, PIC_W - 1);
    y1 = clampi(y1, 0, PIC_H - 1); y2 = clampi(y2, 0, PIC_H - 1);
    if (x1 == x2) {
        for (y = y1 < y2 ? y1 : y2; y <= (y1 > y2 ? y1 : y2); y++)
            plot(s, x1, y);
        return;
    }
    if (y1 == y2) {
        for (x = x1 < x2 ? x1 : x2; x <= (x1 > x2 ? x1 : x2); x++)
            plot(s, x, y1);
        return;
    }
    sx = x2 > x1 ? 1 : -1; dx = abs(x2 - x1);
    sy = y2 > y1 ? 1 : -1; dy = abs(y2 - y1);
    if (dy > dx) {
        n = det = dy; ex = dy / 2; ey = 0;
    } else {
        n = det = dx; ex = 0; ey = dx / 2;
    }
    x = x1; y = y1;
    plot(s, x, y);
    while (n > 0) {
        ey += dy;
        if (ey >= det) { ey -= det; y += sy; }
        ex += dx;
        if (ex >= det) { ex -= det; x += sx; }
        plot(s, x, y);
        n--;
    }
}

/* May the fill spread into (x, y)? */
static int fill_ok(const pic_state *s, int x, int y)
{
    uint8_t p;
    if (x < 0 || x >= PIC_W || y < 0 || y >= PIC_H)
        return 0;
    p = s->buf[y * PIC_W + x];
    if (!s->pri_on && s->vis_on && s->vis_col != 15)
        return (p & 0x0F) == 15;
    if (s->pri_on && !s->vis_on && s->pri_col != 4)
        return (p >> 4) == 4;
    return s->vis_on && (p & 0x0F) == 15 && s->vis_col != 15;
}

/* Scan-line flood fill. The filled area does not depend on visiting order. */
static void fill(pic_state *s, int x0, int y0)
{
    static int16_t stack[PIC_W * PIC_H * 2][2];
    int sp = 0;

    if (!s->vis_on && !s->pri_on)
        return;
    stack[sp][0] = (int16_t)x0; stack[sp][1] = (int16_t)y0; sp++;
    while (sp > 0) {
        int x, y, up = 1, down = 1;
        sp--;
        x = stack[sp][0]; y = stack[sp][1];
        if (!fill_ok(s, x, y))
            continue;
        while (fill_ok(s, x - 1, y))
            x--;
        while (fill_ok(s, x, y)) {
            plot(s, x, y);
            if (fill_ok(s, x, y - 1)) {
                if (up) { stack[sp][0] = (int16_t)x; stack[sp][1] = (int16_t)(y - 1); sp++; up = 0; }
            } else {
                up = 1;
            }
            if (fill_ok(s, x, y + 1)) {
                if (down) { stack[sp][0] = (int16_t)x; stack[sp][1] = (int16_t)(y + 1); sp++; down = 0; }
            } else {
                down = 1;
            }
            x++;
        }
    }
}

/* Pen plot, AGI 6663h. Size 0-7, circle or square, solid or splatter.
 * Splatter: 8-bit shift register seeded with the texture byte OR 1;
 * shift right, XOR B8h when a 1 falls out; draw when the low bits are 10. */
static void brush(pic_state *s, int x, int y)
{
    int size = s->pat_code & 7;
    const uint16_t *rows = s->t->circle[size];
    int px = x * 2 - size, py, r, b;
    unsigned tex = s->pat_num | 1;
    int width = (2 * size + 1) * 2;

    if (px < 0) px = 0;
    if (px > 320 - 2 * size) px = 320 - 2 * size;
    px /= 2;
    py = y - size;
    if (py < 0) py = 0;
    if (py > 167 - 2 * size) py = 167 - 2 * size;

    for (r = 0; r < 2 * size + 1; r++) {
        uint16_t word = rows[r];
        int cx = px;
        for (b = 0; b <= width; b += 4) {
            if ((s->pat_code & 0x10) || (s->t->bin_list[b >> 1] & word)) {
                int draw = 1;
                if (s->pat_code & 0x20) {
                    unsigned carry = tex & 1;
                    tex >>= 1;
                    if (carry)
                        tex ^= 0xB8;
                    draw = (tex & 3) == 2;
                }
                if (draw)
                    plot(s, cx, py + r);
            }
            cx++;
        }
    }
}

/* ---- command loop ---------------------------------------------------- */

/* AGI 55BDh / CGA_GRAF 0015h: the colour as the buffer keeps it. On CGA
 * that is a CGA code (two 2-bit pixels): composite uses table byte 0, RGB
 * byte 1 on odd rows and byte 2 on even rows. */
static void set_vis(pic_state *s, int c)
{
    s->vis_col = s->vis_even = (uint8_t)c;
    if (s->cga == 1) {
        s->vis_col = s->vis_even = s->t->cga_pic[c][0];
    } else if (s->cga == 2) {
        s->vis_col = s->t->cga_pic[c][1];
        s->vis_even = s->t->cga_pic[c][2];
    }
}

void picture_draw(uint8_t buf[PIC_W * PIC_H], const uint8_t *data, size_t len, const drv_tables *t)
{
    picture_draw_cga(buf, data, len, t, 0);
}

void picture_draw_cga(uint8_t buf[PIC_W * PIC_H], const uint8_t *data, size_t len, const drv_tables *t, int cga)
{
    pic_state st, *s = &st;
    int x, y, v, nx, ny;

    memset(s, 0, sizeof *s);
    s->buf = buf; s->d = data; s->len = len; s->t = t;
    s->cga = cga;
    s->vis_col = s->vis_even = 15; s->pri_col = 4;

    while (s->pos < s->len) {
        int op = next_byte(s);
        switch (op) {
        case 0xFF:
            return;
        case 0xF0:
            set_vis(s, next_byte(s) & 0x0F); s->vis_on = 1;
            break;
        case 0xF1:
            s->vis_on = 0;
            break;
        case 0xF2:
            s->pri_col = next_byte(s) & 0x0F; s->pri_on = 1;
            break;
        case 0xF3:
            s->pri_on = 0;
            break;
        case 0xF4: /* Y corner: vertical step first */
        case 0xF5: { /* X corner: horizontal step first */
            int horiz = op == 0xF5;
            if (!coords(s, &x, &y))
                break;
            plot(s, x, y);
            while ((v = param(s)) >= 0) {
                if (horiz) { line(s, x, y, v, y); x = v; }
                else       { line(s, x, y, x, v); y = v; }
                horiz = !horiz;
            }
            break;
        }
        case 0xF6: /* absolute lines */
            if (!coords(s, &x, &y))
                break;
            plot(s, x, y);
            while (coords(s, &nx, &ny)) {
                line(s, x, y, nx, ny);
                x = nx; y = ny;
            }
            break;
        case 0xF7: /* relative lines: sign + 3 bits in each nibble */
            if (!coords(s, &x, &y))
                break;
            plot(s, x, y);
            while ((v = param(s)) >= 0) {
                int dx = (v >> 4) & 0x0F, dy = v & 0x0F;
                if (dx & 8) dx = -(dx & 7);
                if (dy & 8) dy = -(dy & 7);
                line(s, x, y, x + dx, y + dy);
                x += dx; y += dy;
            }
            break;
        case 0xF8:
            while (coords(s, &x, &y))
                fill(s, x, y);
            break;
        case 0xF9:
            s->pat_code = (uint8_t)next_byte(s);
            break;
        case 0xFA:
            for (;;) {
                if (s->pat_code & 0x20) {
                    if ((v = param(s)) < 0)
                        break;
                    s->pat_num = (uint8_t)v;
                }
                if (!coords(s, &x, &y))
                    break;
                brush(s, x, y);
            }
            break;
        default:
            /* anything else is skipped, as the interpreter does */
            break;
        }
    }
}
