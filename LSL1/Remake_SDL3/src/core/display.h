/* display.h - turn the 160x168 AGI buffer into the screen each original
 * display driver showed.
 *
 *   EGA       320x200, 16 colours. VGA and PCjr/Tandy look the same in v2.917.
 *   CGA RGB   320x200, 4 colours (the -r option: blue, green, red, brown).
 *   CGA comp  640x200 dots on a composite monitor (the CGA default), shown
 *             as one artifact colour per 4 dots.
 *   Hercules  720x348 mono, each AGI pixel 4x2 dots.
 * Each mode copies the matching *_GRAF.OVL routine; see
 * Original_IBM/docs/GRAPHICS.md. The screen is kept as palette indices.
 */
#ifndef LSL_DISPLAY_H
#define LSL_DISPLAY_H

#include <stdint.h>
#include "drvtab.h"
#include "picture.h"

typedef enum { DM_EGA, DM_CGA_RGB, DM_CGA_COMP, DM_HERCULES, DM_COUNT } display_mode;

#define SCREEN_MAX_W 720
#define SCREEN_MAX_H 350

typedef struct {
    display_mode mode;
    int w, h;
    int pic_x, pic_y;        /* where the picture area starts */
    int scale_x, scale_y;    /* screen dots per AGI pixel */
    uint32_t palette[256];   /* 0xRRGGBB */
    uint8_t pix[SCREEN_MAX_W * SCREEN_MAX_H];
} screen;

const char *display_mode_name(display_mode m);

/* Set the size and palette for a mode and clear to its background. */
void screen_init(screen *s, display_mode m);

/* Copy the picture buffer to the screen. which: 0 visual, 1 priority. */
void screen_put_picture(screen *s, const drv_tables *t, const uint8_t buf[PIC_W * PIC_H], int which);

/* Draw a decoded cel (w*h colours, key = transparent) on the screen at AGI
 * position (x, y) inside the picture area, as the mode's view code does.
 * run_pos comes from view_decode_cel (only Hercules uses it).
 * cga_rgb_table is the per-view RGB table the CGA driver keeps changing
 * (start it as a copy of t->cga_view_rgb for each new view). */
void screen_put_cel(screen *s, const drv_tables *t, const uint8_t *cel, const uint8_t *run_pos,
                    int w, int h, int key, int x, int y, uint8_t cga_rgb_table[16]);

/* CGA composite only: give each of the 640 dots its own brightness, the
 * way DOSBox 0.74 does (VGA_Draw_CGA16_Line): the colour comes from the
 * dot's group of 4, the brightness from the 4 bits around the dot. Call it
 * once the screen is drawn; before it every dot holds its group's nibble.
 * Edges come out smoother, mainly on text. Does nothing in other modes. */
void screen_composite_filter(screen *s);

#endif
