/* text.c - text, the input line, the parser and menus.
 *
 * Step 3 version: everything that changes the game's state is here and
 * follows the original (waiting for keys, the input line, the parser, the
 * line editor of get.string/get.num). The text is written into a 40x25
 * grid of characters (text_cells) so tests can read it; the real look of
 * message boxes, fonts and menus comes in step 4.
 */
#include <stdio.h>
#include <string.h>
#include "agi.h"
#include "text.h"
#include "herc.h"
#include "trace.h"

char text_cells[25][41];
uint16_t text_attr[25][40];
text_window_t text_window;

static int status_on;               /* DS:05D9 */
static int pic_end;                 /* DS:05DF: pic_row + 21 (configure.screen) */
static int status_row = 21;         /* DS:05DB */
static int input_row = 23;          /* DS:05D5 */
static int pic_row = 0;             /* DS:05DD */
static int attr_fg = 15, attr_bg;   /* DS:05CD, DS:05CF */
static uint16_t cur_attr = 15;      /* DS:05D1 */
static char cursor_char;            /* DS:05D7 */
static int window_open;

/* What the text grid held when the message box opened. The original draws
 * the box over the screen and puts back what was under it when it closes
 * (AGI 5544h); here the renderer draws these cells under the box and the
 * cells written since over it, and closing puts these back under the box. */
char text_under_cells[25][41];
uint16_t text_under_attr[25][40];

static char line[41];               /* DS:0F9C the input line */
static int line_len;                /* DS:0FF0 */
static char prev_line[41];          /* DS:0FC6 for echo.line */

static void attr_fill(int top, int bottom, uint16_t a);
void menu_reset(void);

char parse_buf[80];
const char *parse_word_at[10];

void text_init(void)
{
    memset(text_cells, ' ', sizeof text_cells);
    for (int r = 0; r < 25; r++) text_cells[r][40] = 0;
    attr_fill(0, 24, TEXT_NONE);
    memset(&text_window, 0, sizeof text_window);
    menu_reset();
    status_on = 0;
    status_row = 21;
    input_row = 23;
    pic_row = 0;
    attr_fg = 15;
    attr_bg = 0;
    cur_attr = 15;
    cursor_char = 0;
    window_open = 0;
    pic_end = 0;
    text_escape = (char)G.ds[0x0D0D];
    line_len = 0;
    line[0] = prev_line[0] = 0;
}

/* AGI 773Ch: the attribute byte text is written with. In graphics mode a
 * background other than black means black on white (80h = drawn inverted). */
static uint8_t make_attr(int fg, int bg)
{
    if (G.display_type == 2)                                /* Hercules */
        return fg > bg ? 0x07 : 0x70;
    if (G.text_mode)
        return (uint8_t)((bg << 4) | fg);
    if (bg)
        return 0x8F;
    if (G.display_type >= 3)       /* (the original: also any machine but 0; the remake
                                     * maps CGA on a Tandy too, for Tandy sound with CGA) */
        return (uint8_t)fg;
    /* CGA: the colour becomes one of the mode's four (AGI 77AAh) */
    static const uint8_t cga4[16] = { 0, 1, 1, 1, 2, 2, 2, 3, 3, 1, 1, 1, 2, 2, 2, 3 };
    return cga4[fg & 15];
}

/* Remake addition (Alt+G): the display changed mid-game. Work out the
 * current attribute again and move the text already on the screen to the
 * new mode's colours (CGA has only 4; going back, CGA white goes back to
 * white), then draw the input line again. */
void text_display_changed(int old_type)
{
    static const uint8_t cga4[16] = { 0, 1, 1, 1, 2, 2, 2, 3, 3, 1, 1, 1, 2, 2, 2, 3 };
    static const uint8_t from_cga[4] = { 0, 3, 5, 15 };
    int was_cga = old_type <= 1, now_cga = G.display_type <= 1;
    cur_attr = make_attr(attr_fg, attr_bg);
    if (G.text_mode || was_cga == now_cga)
        return;
    for (int r = 0; r < 25; r++)
        for (int c = 0; c < 40; c++) {
            uint16_t *a[2] = { &text_attr[r][c], &text_under_attr[r][c] };
            for (int k = 0; k < 2; k++) {
                uint16_t v = *a[k], low = v & 0xFF;
                if ((v & TEXT_NONE) || (low & 0x80))
                    continue;
                low = now_cga ? cga4[low & 15] : from_cga[low & 3];
                *a[k] = (uint16_t)((v & TEXT_GREY) | low);
            }
        }
}

unsigned text_attr_of(int fg, int bg) { return make_attr(fg & 15, bg & 15); }

void text_set_attr(int fg, int bg)                          /* AGI 770Eh */
{
    attr_fg = fg & 15;
    attr_bg = bg & 15;
    cur_attr = make_attr(attr_fg, attr_bg);
}

/* A line break goes to column 0 of the next row (AGI 2A34h; DS:0E8A is 0
 * except while a message box is printed). */
static void attr_fill(int top, int bottom, uint16_t a)
{
    for (int r = top; r <= bottom && r < 25; r++)
        for (int c = 0; c < 40; c++)
            if (r >= 0) text_attr[r][c] = a;
}

static void put_text(int row, int col, const char *s)
{
    int left = 0;
    for (; *s && row < 25; s++) {
        if (*s == '\n' || col >= 40) { row++; col = left; if (*s == '\n') continue; }
        if (row >= 0 && row < 25 && col >= 0 && col < 40) {
            text_cells[row][col] = (char)((unsigned char)*s >= 32 ? *s : ' ');
            text_attr[row][col] = cur_attr;
        }
        col++;
    }
}

/* ---- message formatting (AGI 1F54h) ----
 *
 * Expands %v %m %o %w %s %g and breaks lines at max_w columns in one pass,
 * like AGI 1F93h: at the limit the line breaks at the last space (spaces
 * after it are dropped), or right there if the line has no space. */

typedef struct {
    char *out;
    size_t n, at;
    int col, max, lines, width, max_lines;
    long space;                         /* DS:0D13: last space in this line, -1 none */
} wrap_t;

static void wrap_put(wrap_t *w, char c)
{
    if (w->at + 1 < w->n) w->out[w->at++] = c;
}

static void wrap_newline(wrap_t *w)                         /* AGI 234Eh */
{
    w->lines++;
    if (w->col > w->width) w->width = w->col;
    w->col = 0;
}

/* The character that makes the next one print as it is (DS:0D0D): a
 * backslash, except while saving or restoring (40h, '@'), so that paths
 * show. */
char text_escape = '\\';

static void wrap_fmt(wrap_t *w, const char *s, int depth)   /* AGI 1F93h */
{
    while (*s && w->lines <= w->max_lines) {
        if (w->col >= w->max) {                             /* AGI 2191h */
            if (w->space < 0) {
                wrap_put(w, '\n');
                wrap_newline(w);
                continue;
            }
            size_t sp = (size_t)w->space;
            w->col -= (int)(w->at - sp);
            wrap_newline(w);
            w->out[sp] = '\n';
            size_t from = sp + 1;
            while (from < w->at && w->out[from] == ' ') from++;
            memmove(w->out + sp + 1, w->out + from, w->at - from);
            w->at = sp + 1 + (w->at - from);
            w->space = -1;
            w->col = (int)(w->at - (sp + 1));
            continue;
        }
        char c = *s;
        if (c == text_escape) {                             /* DS:0D0D */
            if (!s[1]) break;
            wrap_put(w, s[1]);
            s += 2;
            w->col++;
            continue;
        }
        if (c == '\n') { wrap_put(w, c); s++; wrap_newline(w); continue; }
        if (c == ' ') { w->space = (long)w->at; wrap_put(w, c); s++; w->col++; continue; }
        if (c != '%' || !s[1]) { wrap_put(w, c); s++; w->col++; continue; }
        char k = s[1];
        s += 2;
        int num = 0;
        while (*s >= '0' && *s <= '9') num = num * 10 + (*s++ - '0');
        char tmp[64];
        const char *ins = NULL;
        switch (k) {
        case 'v': {
            int wd = 0;
            if (*s == '|') { s++; while (*s >= '0' && *s <= '9') wd = wd * 10 + (*s++ - '0'); }
            snprintf(tmp, sizeof tmp, "%0*u", wd, G.var[num & 255]);
            ins = tmp;
            break;
        }
        case 'm': ins = logic_msg(num); break;
        case 'o': {
            int it = G.var[num & 255];
            ins = it < G.nitems ? G.item_name[it] : NULL;
            break;
        }
        case 'w': ins = (num >= 1 && num <= 10 && num - 1 < G.nwords + 1) ? parse_word_at[num - 1] : NULL; break;
        case 's': ins = G.strings[num % 24]; break;
        case 'g': ins = (G.logic[0].data && num >= 1 && num <= G.logic[0].nmsgs) ? G.logic[0].msg[num] : NULL; break;
        default: break;
        }
        if (ins && depth < 8) wrap_fmt(w, ins, depth + 1);
    }
}

/* Returns the number of lines; *width gets the longest line. */
static int format_wrapped(char *out, size_t outlen, const char *raw, int max_w, int *width)
{
    wrap_t w = { out, outlen, 0, 0, max_w, 0, 0, 0, -1 };
    w.max_lines = 19;                                       /* DS:0D09 - 1 */
    if (outlen) wrap_fmt(&w, raw ? raw : "", 0);
    if (outlen) out[w.at] = 0;
    wrap_newline(&w);
    if (width) *width = w.width;
    return w.lines;
}

void msg_format(char *out, size_t outlen, const char *raw)
{
    format_wrapped(out, outlen, raw, 40, NULL);
}

/* ---- waiting for keys ---- */

void keys_flush(void)                                       /* AGI 4482h */
{
    for (;;) {
        trace_poll_shift();                                 /* AGI 59C1h */
        if (!G.host.key_ready || !G.host.key_ready(G.host.ud))
            break;
        G.host.key_read(G.host.ud);
    }
    G.ev_head = G.ev_tail = 0;
}

int key_enter_esc(void)                                     /* AGI 45F0h */
{
    int k = event_key();
    if (k == 0x0D) return 1;
    if (k == 0x1B) return 0;
    return -1;
}

/* Before a wait loop looks for a key again: if none has come, time passes. */
static void wait_if_no_event(void)
{
    if (G.ev_head == G.ev_tail)
        agi_wait(1);
}

int key_wait_any(void)                                      /* AGI 45D7h */
{
    for (;;) {
        wait_if_no_event();
        if (G.quit || G.error[0]) return 0x1B;
        int k = event_key();
        if (k != 0 && k != -1) return k;
    }
}

int key_wait_enter_esc(void)                                /* AGI 4618h */
{
    keys_flush();
    for (;;) {
        wait_if_no_event();
        if (G.quit || G.error[0]) return 0;
        int r = key_enter_esc();
        if (r != -1) return r;
    }
}

/* ---- message boxes ---- */

/* AGI 1D96h: format the message and put it in a box. With force, the box
 * is width characters wide and (if lines isn't 0) lines high, whatever the
 * text needs; the save screens use that to make room. */
static void open_window_ex(const char *raw, int row, int col, int width, int force_lines, int force,
                           char *buf, size_t buflen)
{
    int w;
    if (width <= 0) width = 30;
    int lines = format_wrapped(buf, buflen, raw, width, &w);
    if (lines > text_rows_max()) lines = text_rows_max();
    if (force) {
        w = width;
        if (force_lines) lines = force_lines;
    }
    text_window_t *b = &text_window;
    if (!b->open) {
        memcpy(text_under_cells, text_cells, sizeof text_cells);
        memcpy(text_under_attr, text_attr, sizeof text_attr);
    }
    b->lines = lines;
    b->width = w;
    b->row = (row >= 0 ? row : (text_rows_max() - 1 - lines) / 2 + 1) + pic_row;     /* DS:0D1F */
    b->col = col >= 0 ? col : (40 - w) / 2;                           /* DS:0D21 */
    /* AGI 1E4Bh: the box in picture coordinates (x in 160ths, y from the top
     * of the picture), 10 pixels wider and taller than the text. */
    b->w = w * 4 + 10;
    b->h = lines * text_row_h() + 10;
    b->x = b->col * 4 - 5;
    b->y = (b->row + lines - pic_row) * text_row_h() + 4 - b->h + 1;
    b->open = 1;
    snprintf(b->text, sizeof b->text, "%s", buf);
}

static void open_window(const char *raw, int row, int col, int width, char *buf, size_t buflen)
{
    open_window_ex(raw, row, col, width, 0, 0, buf, buflen);
}

void text_window_open(const char *raw, int width, int lines, int force)
{
    char buf[1000];
    if (window_open) text_close_window();
    open_window_ex(raw, -1, -1, width, lines, force, buf, sizeof buf);
    window_open = 1;
    if (G.host.message) G.host.message(G.host.ud, buf);
}

int text_print(const char *raw, int row, int col, int width)  /* AGI 1CE8h */
{
    char buf[1000];
    if (window_open) text_close_window();
    open_window(raw, row, col, width, buf, sizeof buf);
    window_open = 1;
    if (G.host.message) G.host.message(G.host.ud, buf);
    if (flag_isset(F_NO_CLOSE)) {
        flag_reset(F_NO_CLOSE);
        return 1;
    }
    int r;
    if (G.var[V_WINDOW_TIME] == 0) {
        r = key_wait_enter_esc() == 1;
    } else {
        uint32_t until = G.ticks + (uint32_t)G.var[V_WINDOW_TIME] * 10;
        while (G.ticks < until) {                           /* AGI 1D5Eh */
            wait_if_no_event();
            if (G.quit || G.error[0] || key_enter_esc() != -1) break;
        }
        r = 1;
        G.var[V_WINDOW_TIME] = 0;
    }
    if (G.quit || G.error[0]) return r;                     /* stopped: leave it up */
    text_close_window();
    return r;
}

void text_close_window(void)                                /* AGI 1F2Bh */
{
    const text_window_t *b = &text_window;
    if (G.error[0]) return;     /* the port stopped: leave the screen as it was (for the checks) */
    if (b->open) {
        /* AGI 5544h: what was under the box comes back */
        int x0 = b->x * 2, x1 = x0 + b->w * 2;
        int y0 = text_pic_top() + b->y, y1 = y0 + b->h;
        for (int r = 0; r < 25; r++)
            for (int c = x0 / 8; c <= (x1 - 1) / 8 && c < 40; c++)
                if (c >= 0 && text_cell_bottom(r) >= y0 && text_cell_top(r) < y1) {
                    text_cells[r][c] = text_under_cells[r][c];
                    text_attr[r][c] = text_under_attr[r][c];
                }
    }
    window_open = 0;
    text_window.open = 0;
}

int text_picture_row(void) { return pic_row; }

/* Text rows in AGI picture rows (2 scan lines each on Hercules, 1 on the
 * others). EGA/CGA: 8 per text row. Hercules: 7 (DS:0D0B, set at AGI
 * 42D3h), and row r >= 1 starts one picture row higher, at 7r - 1
 * (HGC_GRAF 9B08h); the picture starts at row 6 (AGI 784Fh). */
int text_row_h(void) { return G.display_type == 2 ? 7 : 8; }
int text_rows_max(void) { return G.display_type == 2 ? 24 : 20; }    /* DS:0D09 */
int text_pic_top(void)                                      /* DS:136F */
{
    if (G.display_type != 2) return pic_row * 8;
    return pic_row > 1 ? 6 : pic_row * 6;
}
int text_cell_top(int r) { return G.display_type == 2 ? (r ? 7 * r - 1 : 0) : r * 8; }
int text_cell_bottom(int r) { return G.display_type == 2 ? 7 * r + 5 : r * 8 + 7; }

/* show.pic redraws the whole picture area, so text written over it goes. */
void text_picture_shown(void)
{
    int last = G.display_type == 2 ? 24 : pic_row + 20;     /* Hercules: the picture reaches row 24 */
    for (int r = pic_row; r <= last && r < 25; r++) {
        memset(text_cells[r], ' ', 40);
        attr_fill(r, r, TEXT_NONE);
    }
}

void text_display(int row, int col, const char *raw)        /* AGI 2250h */
{
    char buf[1000];
    msg_format(buf, sizeof buf, raw);
    put_text(row, col, buf);
}

/* AGI 77E6h: the fill for clearing. In graphics mode anything but black
 * clears to white (0FFh); in text mode it is always 0. */
static uint16_t clear_attr(int bg)
{
    return (!G.text_mode && bg) ? 0xFF : 0x00;
}

void text_clear_rect(int r1, int c1, int r2, int c2, int attr)
{
    uint16_t a = clear_attr(attr);
    for (int r = r1; r <= r2 && r < 25; r++)
        for (int c = c1; c <= c2 && c < 40; c++)
            if (r >= 0 && c >= 0) { text_cells[r][c] = ' '; text_attr[r][c] = a; }
}

void text_clear_lines(int top, int bottom, int attr)       /* AGI 764Dh */
{
    text_clear_rect(top, 0, bottom, 39, attr);
}

void text_mode(int on)
{
    text_close_window();
    memset(text_cells, ' ', sizeof text_cells);
    for (int r = 0; r < 25; r++) text_cells[r][40] = 0;
    attr_fill(0, 24, TEXT_NONE);
    G.text_mode = on;
    text_set_attr(attr_fg, attr_bg);
    if (on) {
        /* text.screen (AGI 7829h): the whole screen in the text background.
         * The Hercules driver stays in graphics (HGC_GRAF 97A9h). */
        if (G.display_type == 2)    /* AGI 7624h: rows 0-24 cleared with DS:05D1 (70h: white) */
            attr_fill(0, 24, cur_attr == 0x70 ? 0xFF : 0);
        else
            attr_fill(0, 24, (uint16_t)(attr_bg << 4));
    } else {
        /* graphics (AGI 7804h): the picture again, status and input lines */
        text_status_update();
        text_input_redraw();
    }
}
void text_set_cursor_char(int c) { cursor_char = (char)c; }

void text_configure(int pr, int ir, int sr)
{
    pic_row = pr;
    pic_end = pr + 21;
    input_row = ir;
    status_row = sr;
}

void text_status_update(void)                               /* AGI 34BDh */
{
    if (!status_on) return;
    char buf[41];
    int fg = attr_fg, bg = attr_bg;
    text_clear_lines(status_row, status_row, 0xFF);
    text_set_attr(0, 15);
    snprintf(buf, sizeof buf, "Score:%d of %d  ", G.var[V_SCORE], G.var[V_MAX_SCORE]);  /* DS:0F77 */
    put_text(status_row, 1, buf);
    put_text(status_row, 30, flag_isset(F_SOUND) ? "Sound:on " : "Sound:off");          /* DS:0F88 */
    text_set_attr(fg, bg);
}

void text_status_line(int on)
{
    status_on = on;
    if (on) text_status_update();
    else text_clear_lines(status_row, status_row, 0);       /* text_clear_* restores nothing */
}

static const char *ds_str(int ofs) { return (const char *)G.ds + ofs; }

/* Hercules: typing happens in a box (HGC_GRAF 9B92h), on its last row. */
static int herc_box;                /* 1 while the box is up */
static int box_row, box_col, box_drawn;

/* No message box up (DS:0D07 is 0) on Hercules: the input line isn't on the
 * screen, and typing opens the box. */
static int herc_no_box(void) { return G.display_type == 2 && !text_window.open; }

void text_input_redraw(void)                                /* AGI 38D7h */
{
    if (!G.input_enabled) return;
    if (G.display_type == 2) {                              /* AGI 38E7h */
        if (!herc_box) return;
        /* the typed line and the cursor at the box's typing row (AGI 3652h
         * draws each letter there; a rubbed-out one becomes a space) */
        char buf[100];
        int n = snprintf(buf, sizeof buf, "%s%c", line, cursor_char ? cursor_char : ' ');
        while (n < box_drawn && n < (int)sizeof buf - 1) buf[n++] = ' ';
        buf[n] = 0;
        box_drawn = (int)strlen(line) + 1;
        put_text(box_row, box_col, buf);
        return;
    }
    char buf[100];
    snprintf(buf, sizeof buf, "%s%s%c", G.strings[0], line, cursor_char ? cursor_char : ' ');
    text_clear_lines(input_row, input_row, 0);
    put_text(input_row, 0, buf);
}

/* HGC_GRAF 9B92h: a message box with the prompt centred on its first row
 * and a black strip on its last row to type in, white on black. */
static void herc_box_open(const char *prompt, int width)
{
    char text[200], buf[1000];
    int len = (int)strlen(prompt);
    const char *tail;
    if (width < len) { width = len; tail = "\n"; }        /* DS:1E1E */
    else { width++; tail = "\n\n"; }                      /* DS:1E20 */
    int pad = (width - len) / 2;
    snprintf(text, sizeof text, "%*s%s%s", pad, "", prompt, tail);
    if (window_open) text_close_window();
    open_window_ex(text, -1, -1, width, 0, 1, buf, sizeof buf);    /* AGI 1D96h */
    window_open = 1;
    box_row = text_window.row + text_window.lines - 1;      /* DS:0D23 */
    box_col = text_window.col;                              /* DS:0D21 */
    text_clear_rect(box_row, box_col, box_row, box_col + text_window.width - 1, 0);
    text_push_attr();
    text_set_attr(15, 0);
    herc_box = 1;
    box_drawn = 0;
}

static void herc_box_close(void)                            /* HGC_GRAF 9CD3h */
{
    herc_box = 0;
    text_pop_attr();
    text_close_window();
}

/* HGC_GRAF 9C6Bh: keys go to the input line until Enter (Esc counts as
 * Enter after rubbing the line out). Returns 0Dh. */
static int herc_type(int key)
{
    for (;;) {
        switch (key) {
        case 0x00: break;
        case 0x03: case 0x18: input_cancel(); break;
        case 0x05: input_echo(); break;
        case 0x1B: key = 0x0D; input_cancel(); break;
        default: input_line_key(key); break;
        }
        if (key == 0x0D) return key;
        key = key_wait_any();
        if (G.quit || G.error[0]) return 0x0D;
    }
}

/* AGI 35D2h: on Hercules a key other than Enter opens the box. Returns the
 * key the game then sees (v19). */
int input_key(int key)
{
    if (G.display_type == 2 && key != 0x0D) {
        herc_box_open(ds_str(0x1E24), 0x23);                /* "ENTER COMMAND" */
        key = herc_type(key);
        if (G.quit || G.error[0]) return key;               /* stopped: leave it up */
        herc_box_close();
    }
    input_line_key(key);                                    /* AGI 35CAh */
    return key;
}

/* get.string and get.num on Hercules with no box up (AGI 0CF3h, 718Fh):
 * the prompt in the box, and the line editor on its typing row. */
int text_box_edit(const char *raw_prompt, char *dst, int max)
{
    char shown[200];
    msg_format(shown, sizeof shown, raw_prompt);
    herc_box_open(shown, max);                              /* the box is the answer's width */
    int k = text_edit(dst, max, box_row, box_col);
    if (G.quit || G.error[0]) return k;
    herc_box_close();
    return k;
}

int text_herc_box_wanted(void) { return herc_no_box(); }

void text_input_enable(int on)
{
    if (on) text_input_redraw();
    else if (G.display_type != 2) text_clear_lines(input_row, input_row, 0);   /* AGI 387Ah */
}

/* ---- the input line (AGI 3652h) ---- */

void input_line_key(int key)
{
    int max = 40 - (int)strlen(G.strings[0]);
    if (cursor_char) max--;
    if (G.var[V_INPUT_LEN] < max) max = G.var[V_INPUT_LEN];
    switch (key) {
    case 0x08:                                              /* backspace */
        if (line_len) line[--line_len] = 0;
        break;
    case 0x0A:
        break;
    case 0x0D:                                              /* Enter */
        if (line_len == 0) break;
        strcpy(prev_line, line);
        parse_line(line);
        line_len = 0;
        line[0] = 0;
        break;
    default:
        if (line_len < max && key != 0 && line_len < 40) {
            line[line_len++] = (char)key;   /* low byte, as the original */
            line[line_len] = 0;
        }
        break;
    }
    text_input_redraw();
}

void input_cancel(void)                                     /* AGI 3726h */
{
    if (herc_no_box()) return;                              /* AGI 372Bh */
    while (line_len) input_line_key(0x08);
}

void input_echo(void)                                       /* AGI 3753h */
{
    if (!G.input_enabled) return;
    if (herc_no_box()) {                                    /* AGI 375Fh */
        herc_box_open(ds_str(0x1E24), 0x23);
        input_echo();                                       /* AGI 37A5h, now in the box */
        int key = herc_type(0);
        if (G.quit || G.error[0]) return;
        herc_box_close();
        input_line_key(key);
        return;
    }
    if (strlen(prev_line) > (size_t)line_len) {
        strcpy(line, prev_line);
        line_len = (int)strlen(line);
        text_input_redraw();
    }
}

/* ---- the line editor (AGI 0DA9h) ---- */

/* As the original: the text so far is printed at row, col in the current
 * attribute, then each key adds or rubs out one character there. */
int text_edit(char *dst, int max, int row, int col)
{
    char buf[41];
    if (max > 40) max = 40;
    snprintf(buf, sizeof buf, "%s", dst);
    int len = (int)strlen(buf);
    if (len > max - 1) { len = max - 1; buf[len] = 0; }
    put_text(row, col, buf);
    for (;;) {
        if (cursor_char && col + len < 40) {                /* AGI 37F7h */
            text_cells[row][col + len] = cursor_char;
            text_attr[row][col + len] = cur_attr;
        }
        int k = key_wait_any();
        if (G.quit || G.error[0]) return 0x1B;
        if (cursor_char && col + len < 40) {                /* AGI 382Eh */
            text_cells[row][col + len] = ' ';
            text_attr[row][col + len] = cur_attr;
        }
        switch (k) {
        case 0x03: case 0x18:
            while (len) { buf[--len] = 0; text_cells[row][col + len] = ' '; }
            break;
        case 0x08:
            if (len) { buf[--len] = 0; text_cells[row][col + len] = ' '; }
            break;
        case 0x0D: strcpy(dst, buf); return k;
        case 0x1B: return k;
        default:
            if (len < max - 1 && col + len < 40) {
                buf[len] = (char)k;
                text_cells[row][col + len] = (char)k;
                text_attr[row][col + len] = cur_attr;
                buf[++len] = 0;
            }
            break;
        }
    }
}

void text_print_at(int row, int col, const char *s) { put_text(row, col, s); }

void text_put_char(int row, int col, int ch)                /* AGI 29F6h */
{
    if (row < 0 || row >= 25 || col < 0 || col >= 40) return;
    text_cells[row][col] = (char)ch;
    text_attr[row][col] = cur_attr;
}

/* A stack of five (DS:174F, count DS:176D). */
static struct { int fg, bg; uint16_t attr; } attr_stack[5];
static int attr_depth;

void text_push_attr(void)                                   /* AGI 78C2h */
{
    if (attr_depth >= 5) return;
    attr_stack[attr_depth].fg = attr_fg;
    attr_stack[attr_depth].bg = attr_bg;
    attr_stack[attr_depth].attr = cur_attr;
    attr_depth++;
}

void text_pop_attr(void)                                    /* AGI 78FCh */
{
    if (attr_depth == 0) return;
    attr_depth--;
    attr_fg = attr_stack[attr_depth].fg;
    attr_bg = attr_stack[attr_depth].bg;
    cur_attr = attr_stack[attr_depth].attr;
}

static void put16(uint8_t *ds, int ofs, int v) { ds[ofs] = (uint8_t)v; ds[ofs + 1] = (uint8_t)(v >> 8); }
static int get16(const uint8_t *ds, int ofs) { return ds[ofs] | (ds[ofs + 1] << 8); }

/* The text settings in a saved game, at their DS offsets (AGI 2753h). */
void text_save_state(uint8_t *ds)
{
    put16(ds, 0x05CD, attr_fg);
    put16(ds, 0x05CF, attr_bg);
    put16(ds, 0x05D1, cur_attr & 0xFF);
    put16(ds, 0x05D3, G.input_enabled);
    put16(ds, 0x05D5, input_row);
    put16(ds, 0x05D7, (unsigned char)cursor_char);
    put16(ds, 0x05D9, status_on);
    put16(ds, 0x05DB, status_row);
    put16(ds, 0x05DD, pic_row);
    put16(ds, 0x05DF, pic_end);
}

void text_load_state(const uint8_t *ds)
{
    attr_fg = get16(ds, 0x05CD) & 15;
    attr_bg = get16(ds, 0x05CF) & 15;
    cur_attr = (uint16_t)(get16(ds, 0x05D1) & 0xFF);
    G.input_enabled = get16(ds, 0x05D3);
    input_row = get16(ds, 0x05D5);
    cursor_char = (char)get16(ds, 0x05D7);
    status_on = get16(ds, 0x05D9);
    status_row = get16(ds, 0x05DB);
    pic_row = get16(ds, 0x05DD);
    pic_end = get16(ds, 0x05DF);
}

int text_get_line(char *dst, int max, int row, int col, const char *prompt)
{
    char buf[41], shown[200];
    if (max > 40) max = 40;
    snprintf(buf, sizeof buf, "%s", dst);
    int len = (int)strlen(buf);
    if (len > max - 1) { len = max - 1; buf[len] = 0; }
    if (row == -2) row = input_row;
    msg_format(shown, sizeof shown, prompt);
    if (row >= 0) { text_clear_lines(row, row, 0); put_text(row, col, shown); }
    for (;;) {
        int k = key_wait_any();
        switch (k) {
        case 0x03: case 0x18: len = 0; buf[0] = 0; break;
        case 0x08: if (len) buf[--len] = 0; break;
        case 0x0D: strcpy(dst, buf); text_input_redraw(); return k;
        case 0x1B: text_input_redraw(); return k;
        default:
            if (len < max - 1) { buf[len++] = (char)k; buf[len] = 0; }
            break;
        }
        if (row >= 0) {
            char t[250];
            snprintf(t, sizeof t, "%s%s", shown, buf);
            text_clear_lines(row, row, 0);
            put_text(row, col, t);
        }
        if (G.quit || G.error[0]) return 0x1B;
    }
}

/* ---- the parser (AGI 18ACh, 199Dh, 1A6Bh) ---- */

static const char separators[] = " ,.?!();:[]{}";   /* DS:0C5F */
static const char dropped[] = "'`-\"";              /* DS:0C6D */

static int lower(int c) { return (c >= 'A' && c <= 'Z') ? c + 32 : c; }

/* AGI 199Dh: one space between words, no punctuation. */
static void parse_prepare(const char *s)
{
    char *d = parse_buf;
    char *end = parse_buf + sizeof parse_buf - 2;
    while (*s) {
        while (*s && (strchr(separators, *s) || strchr(dropped, *s))) s++;
        if (!*s) break;
        while (*s && !strchr(separators, *s)) {
            if (!strchr(dropped, *s) && d < end) *d++ = *s;
            s++;
        }
        if (!*s) break;
        if (d < end) *d++ = ' ';
    }
    if (d > parse_buf && d[-1] == ' ') d--;
    *d = 0;
}

/* AGI 1A6Bh: the longest dictionary entry at *pos. Returns the word
 * number, 0 for a word to ignore, -1 if not known. */
static int parse_word(char **pos)
{
    const uint8_t *tok = G.words_tok;
    size_t toklen = G.words_tok_len;
    char *in = *pos;
    int found = -1;
    char *found_end = NULL;
    int c = lower((unsigned char)in[0]);
    if (c < 'a' || c > 'z' || !tok)
        goto unknown;
    if ((in[1] == ' ' || in[1] == 0) && (c == 'a' || c == 'i')) {
        found = 0;
        found_end = in + 1 + (in[1] == ' ');
    }
    {
        size_t at = (size_t)((tok[(c - 'a') * 2] << 8) | tok[(c - 'a') * 2 + 1]);
        if (at == 0) goto unknown;
        char *di = in;
        unsigned matched = 0;
        size_t si = at;
        while (si < toklen) {
            unsigned prefix = tok[si];
            if (prefix < matched) break;
            si++;
            if (prefix == matched) {
                for (;;) {
                    if (si >= toklen) break;
                    uint8_t e = tok[si];
                    if ((unsigned)(lower((unsigned char)*di) ^ 0x7F) != (unsigned)(e & 0x7F)) break;
                    di++;
                    matched++;
                    if (e & 0x80) {
                        if (*di == 0 || *di == ' ') {
                            found = (tok[si + 1] << 8) | tok[si + 2];
                            found_end = di + (*di != 0);
                        }
                        break;
                    }
                    si++;
                }
            }
            if (*di == 0) break;
            /* AGI 1BE4h: on to the next entry */
            while (si < toklen && !(tok[si] & 0x80)) si++;
            si += 3;
        }
    }
    if (!found_end)
        goto unknown;
    *pos = found_end;
    if (*found_end) found_end[-1] = 0;
    return found;
unknown:
    {                                                       /* AGI 1BC7h */
        char *e = in;
        while (*e && *e != ' ') e++;
        *e = 0;
    }
    return -1;
}

void parse_line(const char *s)                              /* AGI 18ACh */
{
    memset(parse_word_at, 0, sizeof parse_word_at);
    memset(G.words, 0, sizeof G.words);
    parse_prepare(s);
    int n = 0;
    char *pos = parse_buf;
    while (*pos && n < 10) {
        char *start = pos;
        int w = parse_word(&pos);
        if (w == -1) {
            parse_word_at[n] = start;
            G.var[V_UNKNOWN_WORD] = (uint8_t)(n + 1);
            G.nwords = n + 1;
            flag_set(F_INPUT);
            return;
        }
        if (w != 0) {
            G.words[n] = (uint16_t)w;
            parse_word_at[n] = start;
            n++;
        }
    }
    if (n > 0) {
        G.nwords = n;
        flag_set(F_INPUT);
    }
}

agi_event *text_wait_event(void)                            /* AGI 4529h */
{
    for (;;) {
        agi_event *e = event_get();
        if (e) return e;
        if (G.quit || G.error[0]) return NULL;
        agi_wait(1);
    }
}

/* ---- the inventory screen (status, AGI 31D8h) ---- */

typedef struct { int item; const char *name; int row, col; } inv_entry;

static void inv_draw(const inv_entry *e, int highlight)
{
    if (highlight) text_set_attr(15, 0);
    else text_set_attr(0, 15);
    put_text(e->row, e->col, e->name);
}

void text_inventory(void)
{
    static inv_entry list[256];
    int fg = attr_fg, bg = attr_bg;                         /* AGI 78C2h */
    int n = 0, row = 2, sel = 0, select = flag_isset(F_INV_SELECT);
    agi_event *e;

    text_set_attr(0, 15);
    text_mode(1);                                           /* AGI 7603h: white text screen */
    for (int i = 0; i < G.nitems; i++) {                    /* AGI 3203h */
        if (G.item_room[i] != 0xFF) continue;
        if (i == G.var[V_SEL_ITEM]) sel = n;
        list[n].item = i;
        list[n].name = G.item_name[i] ? G.item_name[i] : "";
        list[n].row = row;
        if (!(n & 1)) list[n].col = 1;                      /* two to a row, the second ending at column 38 */
        else { row++; list[n].col = 39 - (int)strlen(list[n].name); }
        n++;
    }
    if (n == 0) {
        list[0].item = 0;
        list[0].name = (const char *)G.ds + 0x0F16;         /* "nothing" */
        list[0].row = row;
        list[0].col = 16;
        n = 1;
    }
    put_text(0, 11, (const char *)G.ds + 0x0F1E);           /* AGI 3346h: "You are carrying:" */
    for (int i = 0; i < n; i++) inv_draw(&list[i], i == sel && select);
    text_set_attr(0, 15);
    if (select) put_text(24, 2, (const char *)G.ds + 0x0F30);
    else put_text(24, 4, (const char *)G.ds + 0x0F55);

    if (!select) {
        text_wait_event();
    } else {
        while ((e = text_wait_event()) != NULL) {
            if (e->type == EV_KEY) {
                if (e->value == 0x0D) { G.var[V_SEL_ITEM] = (uint8_t)list[sel].item; break; }
                if (e->value == 0x1B) { G.var[V_SEL_ITEM] = 0xFF; break; }
            } else if (e->type == EV_DIR) {                 /* AGI 33FCh */
                int to = sel;
                switch (e->value) {
                case 1: to = sel - 2; break;
                case 3: to = sel + 1; break;
                case 5: to = sel + 2; break;
                case 7: to = sel - 1; break;
                default: break;
                }
                if (to < 0 || to >= n) to = sel;
                if (to != sel) {                            /* AGI 3464h */
                    inv_draw(&list[to], 1);
                    inv_draw(&list[sel], 0);
                    sel = to;
                }
            }
        }
    }
    if (G.quit || G.error[0]) return;                       /* stopped: leave it up */
    text_set_attr(fg, bg);                                  /* AGI 78FCh */
    text_mode(0);                                           /* AGI 7804h */
}

/* ---- menus (AGI 9056h..9636h) ----
 *
 * The original keeps menus and items in circular lists; here they are
 * arrays in the order they were added, which walks the same way. */

typedef struct { const char *name; int row, col, enabled, ctl, menu; } menu_item;
typedef struct { const char *name; int col, enabled, first, count, cur; } menu_head;
static menu_item items[100];
static menu_head menus[12];
static int nitems_menu, nmenus;
static int menu_submitted;          /* DS:1D20 */
static int menu_wanted;             /* DS:1D18 */
static int menu_next_col = 1;       /* DS:1D1A */
static int item_row;                /* DS:1D1C */
static int item_col;                /* DS:1D1E */
text_box_t text_menu_box;

void menu_reset(void)
{
    nitems_menu = nmenus = 0;
    menu_submitted = menu_wanted = 0;
    menu_next_col = 1;
    memset(&text_menu_box, 0, sizeof text_menu_box);
}

void menu_add(const char *name)                             /* set.menu AGI 9056h */
{
    if (menu_submitted || nmenus >= 12) return;
    if (nmenus > 0 && menus[nmenus - 1].count == 0)
        menus[nmenus - 1].enabled = 0;                      /* a menu with no items */
    menu_head *m = &menus[nmenus++];
    m->name = name ? name : "";
    m->col = menu_next_col;
    m->enabled = 1;
    m->first = nitems_menu;
    m->count = 0;
    m->cur = nitems_menu;
    menu_next_col += (int)strlen(m->name) + 1;
    item_row = 1;
}

void menu_add_item(const char *name, int ctl)               /* set.menu.item AGI 9108h */
{
    if (menu_submitted || nmenus == 0 || nitems_menu >= 100) return;
    menu_head *m = &menus[nmenus - 1];
    menu_item *it = &items[nitems_menu++];
    it->name = name ? name : "";
    if (item_row == 1) {                                    /* the first item sets the column */
        int len = (int)strlen(it->name);
        item_col = len + m->col < 39 ? m->col : 39 - len;
    }
    it->row = ++item_row;
    it->col = item_col;
    it->enabled = 1;
    it->ctl = ctl;
    it->menu = nmenus - 1;
    m->count++;
}

void menu_submit(void)                                      /* submit.menu AGI 91F3h */
{
    if (nmenus > 0 && menus[nmenus - 1].count == 0)
        menus[nmenus - 1].enabled = 0;
    menu_submitted = 1;
}

void menu_enable(int ctl, int on)                           /* AGI 9298h */
{
    for (int i = 0; i < nitems_menu; i++)
        if (menus[items[i].menu].enabled && items[i].ctl == ctl)
            items[i].enabled = on;
}

void menu_enable_all(void)                                  /* AGI 9247h */
{
    for (int i = 0; i < nitems_menu; i++)
        if (menus[items[i].menu].enabled)
            items[i].enabled = 1;
}

void menu_request(void)                                     /* menu.input AGI 92EAh */
{
    if (flag_isset(F_MENU))
        menu_wanted = 1;
}

/* Write a menu name or item: highlighted = white on black (AGI 9509h),
 * else black on white (955Eh). A disabled one is drawn greyed (DS:0E9C). */
static void menu_text(int row, int col, const char *name, int highlight, int disabled)
{
    int fg = attr_fg, bg = attr_bg;
    if (highlight) text_set_attr(15, 0);
    else text_set_attr(0, 15);
    if (disabled && G.display_type != 4) cur_attr |= TEXT_GREY;
    put_text(row, col, name);
    text_set_attr(fg, bg);
}

static void item_draw(int i, int highlight)
{
    menu_text(items[i].row, items[i].col, items[i].name, highlight, !items[i].enabled);
}

static void menu_open(int m)                                /* AGI 9490h */
{
    menu_head *h = &menus[m];
    menu_text(0, h->col, h->name, 1, !h->enabled);
    if (h->count == 0) return;
    /* AGI 95C4h: the box, from the first item's width and the item count */
    const menu_item *f = &items[h->first];
    int len = (int)strlen(f->name);
    text_menu_box.w = len * 4 + 8;
    text_menu_box.h = h->count * text_row_h() + 2 * text_row_h();
    text_menu_box.x = (f->col - 1) * 4;
    text_menu_box.y = (h->count + 2 - pic_row) * text_row_h() + text_row_h() - 1 - text_menu_box.h + 1;
    text_menu_box.open = 1;
    for (int i = h->first; i < h->first + h->count; i++)
        item_draw(i, i == h->cur);
}

static void menu_close(int m, int cur)                      /* AGI 94E2h */
{
    menu_head *h = &menus[m];
    h->cur = cur;
    menu_text(0, h->col, h->name, 0, !h->enabled);
    text_menu_box.open = 0;                                 /* AGI 5544h puts back what was under it */
    for (int i = h->first; i < h->first + h->count; i++)
        for (int c = items[i].col; c < items[i].col + (int)strlen(items[i].name) && c < 40; c++) {
            text_cells[items[i].row][c] = ' ';
            text_attr[items[i].row][c] = TEXT_NONE;
        }
}


void menu_run_if_requested(void)                            /* AGI 930Ah */
{
    if (!menu_wanted) return;
    if (!menu_submitted || nmenus == 0) { menu_wanted = 0; return; }
    text_clear_lines(0, 0, 15);
    for (int m = 0; m < nmenus; m++)
        menu_text(0, menus[m].col, menus[m].name, 0, !menus[m].enabled);
    static int cur_menu;                                    /* DS:1D24 */
    if (cur_menu >= nmenus) cur_menu = 0;
    int si = cur_menu, di = menus[si].cur;
    menu_open(si);
    for (;;) {
        agi_event *e = text_wait_event();
        if (!e) return;
        event_numpad(e);                                    /* AGI 46E8h */
        if (e->type == EV_KEY) {
            if (e->value == 0x0D || e->value == 0x1B) {
                if (e->value == 0x0D) {
                    if (!items[di].enabled) continue;
                    event_push(EV_CONTROLLER, items[di].ctl);
                }
                menu_close(si, di);
                cur_menu = si;
                if (status_on) text_status_update();
                else text_clear_lines(0, 0, 0);
                menu_wanted = 0;
                return;
            }
        } else if (e->type == EV_DIR && menus[si].count) {
            menu_head *h = &menus[si];
            int first = h->first, last = h->first + h->count - 1;
            switch (e->value) {
            case 1: item_draw(di, 0); di = di == first ? last : di - 1; item_draw(di, 1); break;
            case 2: item_draw(di, 0); di = first; item_draw(di, 1); break;
            case 4: item_draw(di, 0); di = last; item_draw(di, 1); break;
            case 5: item_draw(di, 0); di = di == last ? first : di + 1; item_draw(di, 1); break;
            case 3: case 6: case 7: case 8:
                menu_close(si, di);
                if (e->value == 3) do si = (si + 1) % nmenus; while (!menus[si].enabled);
                else if (e->value == 7) do si = (si + nmenus - 1) % nmenus; while (!menus[si].enabled);
                else if (e->value == 6) si = nmenus - 1;
                else si = 0;
                di = menus[si].cur;
                menu_open(si);
                break;
            default: break;
            }
        }
        cur_menu = si;
    }
}
