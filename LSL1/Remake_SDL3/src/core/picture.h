/* picture.h - draw an AGI picture resource into the 160x168 screen buffer.
 *
 * Like the interpreter, the buffer holds one byte per AGI pixel: the visual
 * colour in the low nibble and the priority in the high nibble. A new
 * picture starts as white (15) on priority red (4).
 * Port of the interpreter's picture code (AGI 65AEh onwards).
 */
#ifndef LSL_PICTURE_H
#define LSL_PICTURE_H

#include <stddef.h>
#include <stdint.h>
#include "drvtab.h"

#define PIC_W 160
#define PIC_H 168

/* Clear buf to a blank picture (visual 15, priority 4). */
void picture_clear(uint8_t buf[PIC_W * PIC_H]);

/* Replay a picture's drawing commands on top of buf (overlay = no clear). */
void picture_draw(uint8_t buf[PIC_W * PIC_H], const uint8_t *data, size_t len, const drv_tables *t);
/* The same as the game draws it in a CGA mode: the buffer gets CGA codes
 * (cga: 0 none, 1 composite, 2 RGB monitor). */
void picture_draw_cga(uint8_t buf[PIC_W * PIC_H], const uint8_t *data, size_t len, const drv_tables *t, int cga);

#endif
