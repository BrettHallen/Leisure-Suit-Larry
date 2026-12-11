/* drvtab.c - read the driver tables from AGIDATA.OVL (see drvtab.h). */
#include "drvtab.h"

#include <stdio.h>
#include <string.h>

#define DS_BIN_LIST      0x15EF
#define DS_PEN_PTRS      0x160F
#define DS_CGA_PIC       0x1D2C
#define DS_CGA_VIEW_COMP 0x1D5C
#define DS_CGA_VIEW_RGB  0x1D6C
#define DS_HERC          0x1D9E

static uint16_t rd16(const uint8_t *p) { return (uint16_t)(p[0] | (p[1] << 8)); }

int drv_tables_load(drv_tables *t, const agi_game *g, char *err, size_t errlen)
{
    const uint8_t *d = g->agidata;
    int i, s, c;

    memset(t, 0, sizeof *t);
    for (i = 0; i < 16; i++) {
        t->bin_list[i] = rd16(d + DS_BIN_LIST + 2 * i);
        if (t->bin_list[i] != (0x8000 >> i)) {
            snprintf(err, errlen, "AGIDATA.OVL is not the v2.917 one (brush table not found)");
            return -1;
        }
    }
    for (s = 0; s < 8; s++) {
        uint16_t p = rd16(d + DS_PEN_PTRS + 2 * s);
        if ((size_t)p + 2 * (2 * s + 1) > g->agidata_len) {
            snprintf(err, errlen, "AGIDATA.OVL pen table points outside the file");
            return -1;
        }
        for (i = 0; i < 2 * s + 1; i++)
            t->circle[s][i] = rd16(d + p + 2 * i);
    }
    for (c = 0; c < 16; c++)
        for (i = 0; i < 3; i++)
            t->cga_pic[c][i] = d[DS_CGA_PIC + 3 * c + i];
    memcpy(t->cga_view_comp, d + DS_CGA_VIEW_COMP, 16);
    memcpy(t->cga_view_rgb, d + DS_CGA_VIEW_RGB, 16);
    memcpy(t->herc, d + DS_HERC, 128);

    if (t->cga_pic[15][0] != 15 || t->cga_pic[15][1] != 15 || t->cga_pic[15][2] != 15) {
        snprintf(err, errlen, "AGIDATA.OVL CGA table is not where expected");
        return -1;
    }
    for (i = 0; i < 8; i++) {
        if (t->herc[0][i] != 0 || t->herc[15][i] != 0xFF) {
            snprintf(err, errlen, "AGIDATA.OVL Hercules table is not where expected");
            return -1;
        }
    }
    return 0;
}
