/* synth.h - turns the sound player's hardware writes into samples: the
 * Tandy's SN76496-type chip, or the PC speaker. Mono, 16-bit. */
#ifndef LSL_SYNTH_H
#define LSL_SYNTH_H

#include <stdint.h>

void synth_init(int rate);
void synth_set_tandy(int on);           /* 1: the chip is heard, 0: the speaker */
void synth_chip(int b);                 /* a byte to port C0h */
void synth_speaker(int divisor);        /* timer divisor (0 = 65536), or -1 for off */
void synth_render(int16_t *out, int n);

#endif
