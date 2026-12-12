/* text.h - message boxes, text on screen, the input line, the parser and
 * menus. Step 3 keeps what changes the game's state (waits for keys,
 * strings, parsed words); step 4 draws it all with the right fonts.
 */
#ifndef LSL_TEXT_H
#define LSL_TEXT_H

#include <stddef.h>
#include <stdint.h>

void text_init(void);

/* The 40x25 text the game has written (like agisim's screen.txt) and the
 * attribute of each cell (AGI 773Ch): TEXT_NONE = nothing written there,
 * so the picture shows; 80h set = black on white in graphics mode;
 * otherwise colour in the low nibble, background in the high one. */
#define TEXT_NONE 0x100
#define TEXT_GREY 0x200     /* a disabled menu item: dotted (AGI 2C46h) */
extern char text_cells[25][41];
extern uint16_t text_attr[25][40];

/* The message box that is up (AGI 1D96h). x, w are in 160ths of the
 * screen, y, h in pixel rows from the top of the picture area. */
typedef struct {
    int open;
    int row, col, lines, width;     /* the text, in characters */
    int x, y, w, h;                 /* the box */
    char text[1000];                /* lines split by \n */
} text_window_t;
extern text_window_t text_window;

/* The open menu's box (AGI 95C4h), same units as text_window; drawn under
 * the text, white with a black frame. */
typedef struct { int open, x, y, w, h; } text_box_t;
extern text_box_t text_menu_box;
int text_picture_row(void);
/* Text geometry in AGI picture rows (see text.c): row height, most rows a
 * message may have, the picture's top, and each text row's extent. */
int text_row_h(void);
int text_rows_max(void);
int text_pic_top(void);
int text_cell_top(int r);
int text_cell_bottom(int r);
void text_picture_shown(void);

/* Message box (AGI 1CE8h). row/col/width < 0 = centred. Returns 1 if the
 * player pressed Enter (or the box timed out), 0 for Esc. */
int text_print(const char *raw, int row, int col, int width);
void text_close_window(void);                               /* AGI 1F2Bh */
void text_display(int row, int col, const char *raw);       /* AGI 2250h */
void text_clear_lines(int top, int bottom, int attr);       /* AGI 764Dh */
void text_clear_rect(int r1, int c1, int r2, int c2, int attr);
void text_mode(int on);                                     /* text.screen / graphics */
void text_set_attr(int fg, int bg);
unsigned text_attr_of(int fg, int bg);                     /* AGI 773Ch for fg on bg */
void text_display_changed(int old_type);                    /* remake: Alt+G */
void text_configure(int pic_row, int input_row, int status_row);
void text_status_line(int on);
void text_status_update(void);                              /* AGI 34BDh */
void text_input_redraw(void);                               /* AGI 38D7h */
void text_input_enable(int on);                             /* accept/prevent.input */
void text_set_cursor_char(int c);

extern char text_escape;                    /* DS:0D0D */
/* Expand %v %m %o %w %s %g in a message (AGI 1F54h). */
void msg_format(char *out, size_t outlen, const char *raw);

/* Keys on the input line (AGI 3652h) and its commands. */
void input_line_key(int key);
/* A typed key for the input line (AGI 35ADh). On Hercules any key but
 * Enter opens the ENTER COMMAND box and returns when Enter ends it (the
 * key the game then sees, 0Dh). */
int input_key(int key);
/* Hercules with no message box up: get.string/get.num type in a box
 * (text_herc_box_wanted says when), see text.c. */
int text_herc_box_wanted(void);
int text_box_edit(const char *raw_prompt, char *dst, int max);
void input_cancel(void);                                    /* AGI 3726h */
void input_echo(void);                                      /* AGI 3753h */
/* The line editor of get.string/get.num (AGI 0DA9h). Returns the key that
 * ended it (0Dh Enter, 1Bh Esc); dst is only changed on Enter. */
int text_get_line(char *dst, int max, int row, int col, const char *prompt);
/* AGI 0DA9h as the save screens use it: edit dst (max - 1 characters)
 * where it is shown at row, col in the current attribute. */
int text_edit(char *dst, int max, int row, int col);
void text_print_at(int row, int col, const char *s);       /* AGI 2B0Dh + 2390h */
void text_put_char(int row, int col, int ch);              /* AGI 29F6h: any character */
void text_push_attr(void);                                  /* AGI 78C2h */
void text_pop_attr(void);                                   /* AGI 78FCh */
/* A message box that doesn't wait (AGI 1D96h): centred, width wide (with
 * force: exactly, and lines high if lines isn't 0). Close it with
 * text_close_window. */
void text_window_open(const char *raw, int width, int lines, int force);
extern char text_under_cells[25][41];       /* what the open box covers */
extern uint16_t text_under_attr[25][40];
/* The text settings kept in a saved game (DS:05CD..05E0), by DS offset. */
void text_save_state(uint8_t *ds);
void text_load_state(const uint8_t *ds);

/* Parser (AGI 18ACh). */
void parse_line(const char *line);
extern char parse_buf[80];          /* DS:0C9F: the line as the parser cut it */
extern const char *parse_word_at[10];   /* DS:0C87: where each word starts */

/* Waiting for keys (AGI 4482h, 45F0h, 45D7h, 4618h). */
void keys_flush(void);
int key_enter_esc(void);
int key_wait_any(void);
int key_wait_enter_esc(void);

/* Menus (AGI 9056h..92EAh). */
void menu_add(const char *name);
void menu_add_item(const char *name, int controller);
void menu_submit(void);
void menu_enable(int controller, int on);
void menu_request(void);
void menu_run_if_requested(void);
void menu_enable_all(void);
void menu_reset(void);

/* The inventory screen (status, AGI 31D8h). */
void text_inventory(void);

#endif
