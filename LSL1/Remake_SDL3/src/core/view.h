/* view.h - AGI view resources (sprites): loops of run-length encoded cels.
 *
 *   byte 2   number of loops      bytes 3-4  description offset (0 = none)
 *   byte 5.. one 2-byte offset per loop
 * A loop is a cel count then 2-byte cel offsets (from the loop start).
 * A cel is width, height, then a byte with the transparent colour (bits 0-3)
 * and the mirror bits (bit 7 on, bits 4-6 = the loop that owns the data),
 * then rows of runs (high nibble colour, low nibble length), 00 ends a row.
 */
#ifndef LSL_VIEW_H
#define LSL_VIEW_H

#include <stddef.h>
#include <stdint.h>

#define VIEW_MAX_LOOPS 16
#define VIEW_MAX_CELS 32

typedef struct {
    uint8_t w, h, key;
    uint8_t mirrored;   /* drawn flipped in this loop */
    uint16_t offset;    /* offset of the cel header in the view */
} view_cel;

typedef struct {
    int ncels;
    view_cel cel[VIEW_MAX_CELS];
} view_loop;

typedef struct {
    const uint8_t *data;
    size_t len;
    int nloops;
    view_loop loop[VIEW_MAX_LOOPS];
    const char *description;   /* points into data, or NULL */
} agi_view;

/* Returns 0, or -1 if the data is damaged. */
int view_parse(agi_view *v, const uint8_t *data, size_t len);

/* Decode one cel to w*h colour indices (the key colour where nothing is
 * drawn), flipped if the cel is mirrored in this loop.
 * run_pos (may be NULL) gets each pixel's place inside its run (0, 1, ...);
 * the Hercules sprite code needs it. A mirrored cel's runs are counted
 * again after the flip, at most 15 long, the way they are stored. */
void view_decode_cel(const agi_view *v, int loop, int cel, uint8_t *out, uint8_t *run_pos);

#endif
