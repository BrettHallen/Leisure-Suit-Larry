/* trace.c - Sierra's trace window (AGI 8BCAh..8FCFh), a tester's tool.
 *
 * With flag 10 set (LSL1's debug mode, Alt-D, sets it) Scroll Lock opens a
 * box near the top of the screen. Then before every action, and after
 * every test, the interpreter writes the command into the box and waits
 * for a key: any key runs one more command, '+' runs the rest of this
 * logic untraced, Scroll Lock closes the box. trace.info (logic 51 in
 * LSL1) says which logic holds the command names and where the box goes.
 *
 * The original draws the box on the screen once and writes into it with
 * the BIOS; closing it puts back what was under it (AGI 5544h). Here the
 * box has its own text grid, drawn over everything else, so things the
 * game draws while the box is up don't cover it (on the PC they could).
 */
#include <stdio.h>
#include <string.h>
#include "agi.h"
#include "text.h"
#include "trace.h"

trace_box_t trace_box;
int trace_state;                    /* DS:1D06: 0 off, 1 tracing, 2 skipping this logic */
static int new_cycle;               /* DS:1D16: logic 0 began; draw a line of '=' */
static int last_shift;              /* DS:131C: Scroll Lock as last seen, FFh = not yet */
static int cur_row, cur_col;        /* where the next character goes */

void trace_init(void)
{
    memset(&trace_box, 0, sizeof trace_box);
    trace_state = 0;
    new_cycle = 0;
    last_shift = 0xFF;
}

static void box_open(void)                                  /* AGI 8BE7h */
{
    if (trace_state != 0 || !flag_isset(10))
        return;
    trace_state = 1;
    trace_box_t *b = &trace_box;
    b->top = text_picture_row() + G.trace_top + 1;          /* DS:1D0A */
    b->bottom = b->top + G.trace_height - 1;                /* DS:1D0E */
    b->left = 2;                                            /* DS:1D0C */
    b->right = b->left + 35;                                /* DS:1D10 */
    /* AGI 54C8h with DS:1D12 (position) and DS:1D14 (size), colours 040Fh:
     * white with a red frame. x and w in 160ths; the bottom edge is
     * worked out from the text row times 8, without the picture's top row
     * taken off (unlike a message box), so the box sits a little high. */
    b->x = b->left * 4 - 5;
    b->w = 0x9A;
    b->h = G.trace_height * 8 + 10;
    b->y = b->bottom * 8 + 5 - b->h + 1;
    for (int r = 0; r < 25; r++) {
        memset(b->cells[r], ' ', 40);
        b->cells[r][40] = 0;
    }
    memset(b->used, 0, sizeof b->used);
    b->open = 1;
}

static void box_close(void)                                 /* AGI 8CB2h */
{
    if (trace_state == 0)
        return;
    trace_state = 0;
    trace_box.open = 0;
}

/* AGI 59C1h reads the shift state (int 16h, ah=2) before each key: a
 * change of Scroll Lock opens or closes the box. */
void trace_poll_shift(void)
{
    int s = G.host.shift_state ? (G.host.shift_state(G.host.ud) & 0x10) : 0;
    if (last_shift == 0xFF) {
        last_shift = s;
        return;
    }
    if (s == last_shift)
        return;
    last_shift = s;
    if (trace_state == 0) box_open();
    else box_close();
}

const uint8_t *trace_on(const uint8_t *p)                   /* action 95h, AGI 8BCAh */
{
    if (trace_state != 0)
        return p + 1;           /* (the original skips a byte if it is already on) */
    box_open();
    return p;
}

void trace_logic_called(int n)                              /* AGI 12E6h */
{
    if (trace_state == 2)
        trace_state = 1;
    if (n == 0)
        new_cycle = 1;
}

/* ---- writing in the box ---- */

static void scroll(void)                                    /* AGI 8FADh */
{
    trace_box_t *b = &trace_box;
    for (int r = b->top; r < b->bottom; r++) {
        memcpy(&b->cells[r][b->left], &b->cells[r + 1][b->left], (size_t)(b->right - b->left + 1));
        memcpy(&b->used[r][b->left], &b->used[r + 1][b->left], (size_t)(b->right - b->left + 1));
    }
    memset(&b->cells[b->bottom][b->left], ' ', (size_t)(b->right - b->left + 1));
    memset(&b->used[b->bottom][b->left], 0, (size_t)(b->right - b->left + 1));
    cur_row = b->bottom;                    /* (int 10h ah=6 fills with FFh: white) */
    cur_col = b->left;
}

/* One character at the cursor (AGI 29F6h). The original would carry on
 * past column 39 onto the row under the box; here it stops at the edge. */
static void put(int ch)
{
    if (cur_row >= 0 && cur_row < 25 && cur_col < 40) {
        trace_box.cells[cur_row][cur_col] = (char)ch;
        trace_box.used[cur_row][cur_col] = 1;
    }
    cur_col++;
}

static void puts_(const char *s) { while (*s) put((unsigned char)*s++); }

static void printf_(const char *fmt, int a, const char *s)
{
    char buf[80];
    snprintf(buf, sizeof buf, fmt, a, s);
    puts_(buf);
}

/* AGI 8E62h: the arguments in brackets and, if any is a variable, their
 * values on the next row under them. said's arguments are words (2 bytes)
 * with a count first. */
static void args_out(const uint8_t *entry, const uint8_t *args, int said)
{
    int n = said ? *args++ : entry[2];
    int vars = entry[3];
    int row = cur_row, col = cur_col;       /* AGI 2B28h */
    char num[8];
    put('(');
    for (int i = 0; i < n; i++) {
        int v = said ? (args[2 * i] | (args[2 * i + 1] << 8)) : args[i];
        snprintf(num, sizeof num, "%d", v);
        puts_(num);
        if (i + 1 < n) put(',');
    }
    put(')');
    if (!vars)
        return;
    scroll();
    cur_row = row;                          /* AGI 2B4Fh: the scroll moved the */
    cur_col = col;                          /* text up, so this is the new row */
    put('(');
    for (int i = 0, bit = 0x80; i < n; i++, bit >>= 1) {
        int v = said ? (args[2 * i] | (args[2 * i + 1] << 8)) : args[i];
        snprintf(num, sizeof num, "%d", (vars & bit) ? G.var[v & 255] : v);
        puts_(num);
        if (i + 1 < n) put(',');
    }
    put(')');
}

/* AGI 8D44h: one entry, then wait for a key. table is the command table
 * in AGIDATA (DS:061D actions, DS:08F5 tests: handler, argument count,
 * variable bits); names are message (base + number) of the names logic. */
static void entry(int cmd, int table, const uint8_t *args, int base, int result, int said)
{
    const uint8_t *e = G.ds + table + cmd * 4;
    int logic_no = G.cur ? (int)(G.cur - G.logic) : 0;
    scroll();
    if (new_cycle) {
        new_cycle = 0;
        puts_("==========================");                /* DS:1CC2 */
        scroll();
    }
    const agi_logic *names = G.trace_logic ? &G.logic[G.trace_logic] : NULL;
    if (!names || !names->data) {
        /* "%d: %d" (DS:1CDD): the logic, then the command's number. (If
         * trace.info named a logic that isn't loaded, the original takes
         * the logic number from DS:0002, a slip; here it is the logic's.) */
        char buf[16];
        snprintf(buf, sizeof buf, "%d: %d", logic_no, cmd);
        puts_(buf);
    } else {
        const char *name = cmd == 0 ? "return" : NULL;     /* DS:1CEB */
        int m = base + cmd;
        if (!name)
            name = (m >= 1 && m < 256 && m <= names->nmsgs && names->msg[m]) ? names->msg[m] : "";
        printf_("%d: %s", logic_no, name);                 /* DS:1CE4 */
    }
    args_out(e, args, said);
    if (result != -1) {
        cur_row = trace_box.bottom;                         /* AGI 2B0Dh */
        cur_col = trace_box.right - 2;
        puts_(result ? " :T" : " :F");                      /* DS:1CF2 */
    }
    agi_event *ev = NULL;
    while (trace_state != 0) {                              /* AGI 8E24h */
        if (G.ev_head == G.ev_tail)
            agi_wait(1);
        if (G.quit || G.error[0])
            break;
        ev = event_get();                                   /* AGI 8E2Bh */
        if (ev && ev->type == EV_KEY)
            break;
    }
    if (ev && ev->value == '+')
        trace_state = 2;
}

void trace_action(int cmd, const uint8_t *args)             /* AGI 02DAh, 8CDCh */
{
    entry(cmd, 0x061D, args, 0, -1, 0);
}

void trace_test(int result, const uint8_t *test)            /* AGI 07FBh, 8D02h */
{
    entry(test[0], 0x08F5, test + 1, 220, result & 0xFF, test[0] == 0x0E);
}
