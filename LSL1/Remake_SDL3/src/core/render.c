/* render.c - the interpreter's screen (see render.h).
 *
 * Everything is first drawn into a 320x200 grid of "dots", the way the
 * video card's memory holds it:
 *   EGA  a dot is one of the 16 colours.
 *   CGA  a dot is a 2-bit pixel of mode 4 (0-3). The picture buffer
 *        already holds CGA codes (two dots each, CGA_GRAF 9755h/9777h).
 * Then the dots go to the screen: EGA and CGA RGB as they are, CGA
 * composite as one artifact colour per pair of dots (4 screen dots wide),
 * with DOSBox's brightness smoothing (screen_composite_filter).
 * Text mode (the inventory screen etc.) is the 40x25 colour text mode on
 * every card but Hercules, so it is drawn with the EGA colours. */
#include "render.h"

#include <string.h>
#include "agi.h"
#include "cmds.h"
#include "text.h"
#include "trace.h"

#define DW 320
#define DH 200

static uint8_t dots[DW * DH];
static int cga;          /* 0 EGA, 1 CGA composite, 2 CGA RGB */
static int white;        /* 15 on EGA, 3 on CGA */

static void dot(int x, int y, int c)
{
    if (x >= 0 && y >= 0 && x < DW && y < DH)
        dots[y * DW + x] = (uint8_t)c;
}

/* A box filled with an AGI colour. On CGA a colour becomes a code (two
 * dots) per AGI pixel: CGA_GRAF 9955h uses table byte 0 on composite; on
 * RGB byte 2 for even AGI columns and byte 1 for odd ones (no row dither). */
static void fill(const drv_tables *t, int x, int y, int w, int h, int c)
{
    for (int yy = y; yy < y + h; yy++)
        for (int xx = x; xx < x + w; xx++) {
            if (!cga) {
                dot(xx, yy, c);
                continue;
            }
            int ax = xx >> 1;
            int code = cga == 1 ? t->cga_pic[c][0] : t->cga_pic[c][(ax & 1) ? 1 : 2];
            dot(xx, yy, (xx & 1) ? (code & 3) : ((code >> 2) & 3));
        }
}

/* grey: a disabled menu item. AGI 2C37h/2C46h invert the glyph (black on
 * white) and OR in a dot pattern (55h on even rows, AAh on odd), then
 * draw it white on black. */
static void glyph_ex(const uint8_t font[256][8], int x, int y, int ch, int fg, int bg, int grey)
{
    for (int r = 0; r < 8; r++) {
        uint8_t bits = font[ch & 255][r];
        if (grey) {
            if (fg == 0 && bg == white) bits = (uint8_t)~bits;
            bits |= (r & 1) ? 0xAA : 0x55;
            fg = white;
            bg = 0;
        }
        for (int b = 0; b < 8; b++)
            dot(x + b, y + r, (bits & (0x80 >> b)) ? fg : bg);
    }
}

/* AGI 54C8h: a filled box, then a frame one pixel in from its edge:
 * bottom, right, top, left. x and w are in 160ths (2 dots each). */
static void box(const drv_tables *t, int pic_y, int bx, int by, int bw, int bh, int fill_c, int frame)
{
    int x = bx * 2, y = pic_y + by, w = bw * 2, h = bh;
    fill(t, x, y, w, h, fill_c);
    fill(t, x + 2, y + h - 2, w - 4, 1, frame);
    fill(t, x + w - 4, y + 2, 2, h - 4, frame);
    fill(t, x + 2, y + 1, w - 4, 1, frame);
    fill(t, x + 2, y + 2, 2, h - 4, frame);
}

/* One text cell. In graphics mode the BIOS (int 10h ah=9) draws glyph
 * bits in the attribute's colour on black; bit 7 makes AGI draw an
 * inverted glyph, so it reads as black on white. A row cleared with
 * attribute FFh (int 10h ah=6) is all white. On CGA the colour is the
 * attribute's low 2 bits (AGI 77AAh already mapped it to 0-3). */
static void cell(const uint8_t font[256][8], int r, int c, unsigned a, int ch)
{
    int grey = (a & TEXT_GREY) != 0;
    a &= ~TEXT_GREY;
    int fg, bg;
    if (a == TEXT_NONE)
        return;
    if (G.text_mode) {
        fg = a & 15;
        bg = (a >> 4) & 15;
    } else if (a == 0xFF) {
        fg = bg = white;
    } else if (a & 0x80) {
        fg = 0;
        bg = white;
    } else {
        fg = cga ? (a & 3) : (a & 15);
        bg = 0;
    }
    glyph_ex(font, c * 8, r * 8, ch, fg, bg, grey);
}

static void put_picture(int pic_y, const uint8_t *buf, int which)
{
    for (int y = 0; y < PIC_H; y++)
        for (int x = 0; x < PIC_W; x++) {
            uint8_t b = buf[y * PIC_W + x];
            int c = which ? (b >> 4) : (b & 0x0F);
            if (cga) {
                dot(x * 2, pic_y + y, (c >> 2) & 3);
                dot(x * 2 + 1, pic_y + y, c & 3);
            } else {
                dot(x * 2, pic_y + y, c);
                dot(x * 2 + 1, pic_y + y, c);
            }
        }
}


/* ---- Hercules (HGC_GRAF.OVL) ----
 *
 * 720x348 dots, one bit each. The picture buffer's dot patterns (herc.h)
 * go at x 40, from scan line 2 * DS:136F. Text is drawn by the driver's own
 * int 10h (HGC_GRAF 998Ah) with HGC_FONT: 16x12 letters, 16 dots per
 * column from x 40, rows 14 lines apart (row r >= 1 starts at line 14r - 2
 * with two blank lines; row 0 is lines 0-11). Boxes are filled per AGI
 * pixel (4 dots x 2 lines): white for colour 15, black for anything else. */

#define HX0 40

static void hdot(screen *s, int x, int y, int on)
{
    if (x >= 0 && y >= 0 && x < s->w && y < s->h)
        s->pix[y * s->w + x] = (uint8_t)(on != 0);
}

/* HGC_GRAF 98C6h: an AGI-coordinate rectangle (from the picture's top). */
static void hfill(screen *s, int pic_top, int x, int y, int w, int h, int c)
{
    for (int yy = y; yy < y + h; yy++)
        for (int xx = x; xx < x + w; xx++)
            for (int k = 0; k < 8; k++)
                hdot(s, HX0 + xx * 4 + (k & 3), (pic_top + yy) * 2 + (k >> 2), c == 15);
}

static void hbox(screen *s, int pic_top, int bx, int by, int bw, int bh, int fill_c, int frame)
{
    hfill(s, pic_top, bx, by, bw, bh, fill_c);
    hfill(s, pic_top, bx + 1, by + bh - 2, bw - 2, 1, frame);
    hfill(s, pic_top, bx + bw - 2, by + 2, 1, bh - 4, frame);
    hfill(s, pic_top, bx + 1, by + 1, bw - 2, 1, frame);
    hfill(s, pic_top, bx + 1, by + 2, 1, bh - 4, frame);
}

/* HGC_GRAF 99BBh: one letter. The font has 12 words per letter, a pair of
 * them per two scan lines, the first for the lower line. Inverse (attribute
 * 70h bits) flips it; grey ORs in AAAAh. */
static void hglyph(screen *s, int r, int c, int ch, int inverse, int grey)
{
    int y = r ? 14 * r - 2 : 0, x = HX0 + c * 16;
    uint16_t inv = inverse ? 0xFFFF : 0, gr = grey ? 0xAAAA : 0;
    int pairs = r ? 7 : 6;
    for (int p = 0; p < pairs; p++) {
        for (int line = 0; line < 2; line++) {
            uint16_t bits = 0;
            int g = r ? p - 1 : p;              /* the first pair of rows 1-24 is blank */
            if (g >= 0) {
                int w = g * 2 + (line == 0 ? 1 : 0);
                size_t o = (size_t)(ch & 0xFF) * 24 + (size_t)w * 2;
                if (G.herc_font && o + 1 < G.herc_font_len)
                    bits = (uint16_t)((G.herc_font[o] << 8) | G.herc_font[o + 1]);
            }
            bits = (uint16_t)((bits ^ inv) | gr);
            for (int b = 0; b < 16; b++)
                hdot(s, x + b, y + p * 2 + line, bits & (0x8000 >> b));
        }
    }
}

/* HGC_GRAF 9A35h, int 10h ah=6 for one cell: the fill byte FFh is white. */
static void hclear(screen *s, int r, int c, int white_fill)
{
    int y0 = r ? 14 * r - 2 : 0, y1 = r ? 14 * r + 11 : 11;
    for (int y = y0; y <= y1; y++)
        for (int b = 0; b < 16; b++)
            hdot(s, HX0 + c * 16 + b, y, white_fill);
}

static void hcell(screen *s, int r, int c, unsigned a, int ch)
{
    int grey = (a & TEXT_GREY) != 0;
    a &= ~TEXT_GREY;
    if (a == TEXT_NONE)
        return;
    if (a == 0xFF || (a == 0 && ch == ' ')) {
        hclear(s, r, c, a == 0xFF);                         /* a cleared cell */
        return;
    }
    hglyph(s, r, c, ch, (a & 0x70) != 0, grey);
}

static void render_herc(screen *s)
{
    int pic_top = text_pic_top();
    screen_init(s, DM_HERCULES);
    s->pic_y = pic_top * 2;
    if (!G.text_mode && picture_on_screen()) {
        for (int y = 0; y < PIC_H * 2; y++)
            for (int b = 0; b < 80; b++) {
                uint8_t v = G.herc[y * 80 + b];
                for (int k = 0; k < 8; k++)
                    hdot(s, HX0 + b * 8 + k, pic_top * 2 + y, v & (0x80 >> k));
            }
    }
    if (text_menu_box.open && !G.text_mode)
        hbox(s, pic_top, text_menu_box.x, text_menu_box.y, text_menu_box.w, text_menu_box.h, 15, 0);

    int boxed = text_window.open && !G.text_mode;
    for (int r = 0; r < 25; r++)
        for (int c = 0; c < 40; c++) {
            if (boxed)
                hcell(s, r, c, text_under_attr[r][c], (unsigned char)text_under_cells[r][c]);
            else
                hcell(s, r, c, text_attr[r][c], (unsigned char)text_cells[r][c]);
        }
    if (boxed) {
        const text_window_t *b = &text_window;
        hbox(s, pic_top, b->x, b->y, b->w, b->h, 15, 4);
        int row = b->row, col = b->col;
        for (const char *p = b->text; *p; p++) {
            if (*p == '\n') { row++; col = b->col; continue; }
            if (row < 25 && col < 40)
                hglyph(s, row, col, (unsigned char)*p, 1, 0);      /* attribute 70h */
            col++;
        }
        for (int r = 0; r < 25; r++)
            for (int c = 0; c < 40; c++)
                if (text_attr[r][c] != text_under_attr[r][c] || text_cells[r][c] != text_under_cells[r][c])
                    hcell(s, r, c, text_attr[r][c], (unsigned char)text_cells[r][c]);
    }
    if (trace_box.open && !G.text_mode) {                   /* the trace window (trace.c) */
        const trace_box_t *b = &trace_box;
        unsigned a = text_attr_of(0, 15);
        hbox(s, pic_top, b->x, b->y, b->w, b->h, 15, 4);
        for (int r = b->top; r <= b->bottom && r < 25; r++)
            for (int c = 0; c < 40; c++)
                if ((c >= b->left && c <= b->right) || b->used[r][c])
                    hcell(s, r, c, a, (unsigned char)b->cells[r][c]);
    }
}

void render_game(screen *s, const uint8_t font[256][8])
{
    if (G.display_type == 2) {
        render_herc(s);
        return;
    }
    int pic_y = text_picture_row() * 8;
    const drv_tables *t = &G.tables;

    cga = 0;
    if (!G.text_mode && G.display_type <= 1)
        cga = G.display_type == 0 ? 1 : 2;
    white = cga ? 3 : 15;
    screen_init(s, cga == 1 ? DM_CGA_COMP : cga == 2 ? DM_CGA_RGB : DM_EGA);
    s->pic_y = pic_y;
    memset(dots, 0, sizeof dots);

    if (!G.text_mode && picture_on_screen())
        put_picture(pic_y, G.pic, G.show_priority);

    if (text_menu_box.open && !G.text_mode)
        box(t, pic_y, text_menu_box.x, text_menu_box.y, text_menu_box.w, text_menu_box.h, 15, 0);

    /* With a message box up: the text it covers, the box, then the text
     * written since it opened (the save screens write into their box). */
    int boxed = text_window.open && !G.text_mode;
    for (int r = 0; r < 25; r++)
        for (int c = 0; c < 40; c++) {
            if (boxed)
                cell(font, r, c, text_under_attr[r][c], (unsigned char)text_under_cells[r][c]);
            else
                cell(font, r, c, text_attr[r][c], (unsigned char)text_cells[r][c]);
        }

    if (text_window.open && !G.text_mode) {
        /* white with a red frame; black text (attribute 8Fh on CGA) */
        const text_window_t *b = &text_window;
        box(t, pic_y, b->x, b->y, b->w, b->h, 15, 4);
        int row = b->row, col = b->col;
        for (const char *p = b->text; *p; p++) {
            if (*p == '\n') { row++; col = b->col; continue; }
            if (row < 25 && col < 40)
                glyph_ex(font, col * 8, row * 8, (unsigned char)*p, 0, white, 0);
            col++;
        }
        for (int r = 0; r < 25; r++)
            for (int c = 0; c < 40; c++)
                if (text_attr[r][c] != text_under_attr[r][c] || text_cells[r][c] != text_under_cells[r][c])
                    cell(font, r, c, text_attr[r][c], (unsigned char)text_cells[r][c]);
    }

    /* The trace window (trace.c), over everything: white box, red frame,
     * black text (attribute 0 on 15, AGI 8D5Ch). */
    if (trace_box.open && !G.text_mode) {
        const trace_box_t *b = &trace_box;
        unsigned a = text_attr_of(0, 15);
        box(t, pic_y, b->x, b->y, b->w, b->h, 15, 4);
        for (int r = b->top; r <= b->bottom && r < 25; r++)
            for (int c = 0; c < 40; c++)
                if ((c >= b->left && c <= b->right) || b->used[r][c])
                    cell(font, r, c, a, (unsigned char)b->cells[r][c]);
    }

    /* dots -> screen */
    if (cga == 1) {
        /* composite: each pair of dots is one nibble = one artifact colour,
         * 4 of the 640 dots wide (left dot = high bits) */
        for (int y = 0; y < DH; y++)
            for (int x = 0; x < DW; x += 2) {
                uint8_t n = (uint8_t)((dots[y * DW + x] << 2) | dots[y * DW + x + 1]);
                uint8_t *o = &s->pix[y * s->w + x * 2];
                o[0] = o[1] = o[2] = o[3] = n;
            }
        screen_composite_filter(s);
    } else {
        for (int y = 0; y < DH; y++)
            memcpy(&s->pix[y * s->w], &dots[y * DW], DW);
    }
}
