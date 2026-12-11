/* herc.h - the Hercules screen buffer (HGC_GRAF.OVL and HGC_OBJS.OVL).
 *
 * On a Hercules card the interpreter keeps a second buffer next to the
 * 160x168 picture buffer (seg [DS:1369] = [DS:1365] + 690h): two scan lines
 * of 80 bytes per picture row, each byte two AGI pixels of 4 dots. The
 * picture is turned into dot patterns all at once (HGC_GRAF 97D9h) and the
 * sprites draw their own patterns into it (HGC_OBJS 9DCFh), which differ
 * from the picture's. The screen shows this buffer. */
#ifndef LSL_HERC_H
#define LSL_HERC_H

#include <stdint.h>
#include "picture.h"

#define HERC_BPL 80                         /* bytes per scan line */
#define HERC_SIZE (PIC_H * 2 * HERC_BPL)

/* 1 when the game runs with the Hercules driver. */
int herc_on(void);

/* HGC_GRAF 97D9h: the whole picture buffer (colours, or the priorities
 * while show.pri.screen is up) as dot patterns. Does nothing off Hercules. */
void herc_convert(void);

/* HGC_OBJS 9DCFh, one pixel of a sprite: AGI pixel (x, y) gets colour c;
 * run_i is its place in its run of the cel's RLE data, and phase the
 * cel-height countdown for its row. */
void herc_sprite_pixel(int x, int y, int c, int run_i, int phase);

/* HGC_OBJS 9CF9h/9D64h: the bytes under an object (rows y.., h of them,
 * from AGI column x, w wide) saved and put back. herc_save_size gives the
 * room needed. */
int herc_save_size(int x, int w, int h);
void herc_save(uint8_t *dst, int x, int y, int w, int h);
void herc_restore(const uint8_t *src, int x, int y, int w, int h);

#endif
