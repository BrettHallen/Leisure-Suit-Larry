/* drvtab.h - tables the display drivers use, read from the owner's AGIDATA.OVL.
 *
 * AGIDATA.OVL is the interpreter's data segment, so file offset = DS offset.
 * Offsets are for the v2.917 AGIDATA.OVL dated 1 Dec 1987 (both of Brett's
 * copies have it). See Original_IBM/docs/GRAPHICS.md.
 */
#ifndef LSL_DRVTAB_H
#define LSL_DRVTAB_H

#include <stdint.h>
#include "resource.h"

typedef struct {
    uint16_t bin_list[16];      /* DS:15EF 8000h..0001h, tested by the brush code (AGI 66E7h) */
    uint16_t circle[8][15];     /* pen shapes, sizes 0-7, via pointers at DS:160F (AGI 666Dh) */
    uint8_t cga_pic[16][3];     /* DS:1D2C composite code, RGB odd row, RGB even row (CGA_GRAF 0015h) */
    uint8_t cga_view_comp[16];  /* DS:1D5C view colours, composite (CGA_GRAF 0090h) */
    uint8_t cga_view_rgb[16];   /* DS:1D6C view colours, RGB (CGA_GRAF 004Ch) */
    uint8_t herc[16][8];        /* DS:1D9E 4 row phases x 2 scan lines (HGC_GRAF 00C8h) */
} drv_tables;

/* Returns 0, or -1 with a message if the tables are not where expected. */
int drv_tables_load(drv_tables *t, const agi_game *g, char *err, size_t errlen);

#endif
