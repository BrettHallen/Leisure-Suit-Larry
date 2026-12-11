/* render.h - draw what the interpreter shows (picture, sprites, text,
 * message box) on a screen, the way the display driver does.
 * EGA, CGA (composite and RGB) and Hercules. */
#ifndef LSL_RENDER_H
#define LSL_RENDER_H

#include <stdint.h>
#include "display.h"

void render_game(screen *s, const uint8_t font[256][8]);

#endif
