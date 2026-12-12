/* font.h - the 8x8 text font: 256 characters, 8 rows each, leftmost dot
 * in bit 7 (the layout of the PC's ROM font). */
#ifndef LSL_FONT_H
#define LSL_FONT_H

#include <stdint.h>

/* Fill font with the built-in fallback (characters 0-127; the rest blank). */
void font_fallback(uint8_t font[256][8]);

/* Load an 8x8 ROM font dump (1024 or 2048 bytes, e.g. ibm-ega__8x8.bin
 * from github.com/spacerace/romfont). Returns 1 if it worked. */
int font_load(uint8_t font[256][8], const char *path);

/* Look for ibm-ega__8x8.bin (or the PC/VGA 8x8 dumps) in the game folder
 * and up to two folders above it (so LSL1/Original_IBM is found from
 * Original_IBM/Game_Files/Game). Returns 1 if one was loaded. */
int font_find(uint8_t font[256][8], const char *game_dir);

#endif
