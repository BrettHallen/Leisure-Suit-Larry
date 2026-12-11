/* synth.c - makes the sound the player writes to the hardware (see synth.h).
 *
 * The Tandy 1000's sound chip (an NCR 8496, the same as the TI SN76496):
 * three square-wave tones and a noise voice, clocked at 3.579545 MHz. Each
 * tone counts down at clock/16 and flips its output when the count runs
 * out; the count is the 10-bit divider. The noise has a shift register
 * clocked at clock/512, /1024, /2048 or by tone 3. The volume of each
 * voice drops 2 dB per attenuation step; 15 is off.
 *
 * The PC speaker: the timer (1.193182 MHz) divided by the divisor, as a
 * square wave, on or off.
 *
 * Both are worked out a few times per output sample and averaged, so high
 * notes don't alias much.
 */
#include "synth.h"

#include <math.h>
#include <string.h>

#define CHIP_CLOCK 3579545.0
#define PIT_CLOCK 1193182.0
#define SUB 8                           /* steps per output sample for the speaker */

static struct {
    int rate;
    int tandy;
    /* chip */
    int latch;                          /* the register the last latch byte chose (0-7) */
    int period[4];                      /* tones 0-2: 10-bit divider; [3] noise control (3 bits) */
    int att[4];
    double count[4];                    /* clocks (of clock/16) until the next flip */
    int out[4];                         /* +1 / -1 */
    unsigned lfsr;
    int noise_flip;
    double vol[16];
    /* speaker */
    int spk_on;
    double spk_period;                  /* output samples per half wave */
    double spk_phase;
} S;

void synth_init(int rate)
{
    memset(&S, 0, sizeof S);
    S.rate = rate;
    for (int i = 0; i < 16; i++)
        S.vol[i] = i == 15 ? 0.0 : 0.25 * pow(10.0, -2.0 * i / 20.0);
    for (int v = 0; v < 4; v++) { S.att[v] = 15; S.out[v] = 1; S.period[v] = 0; }
    S.lfsr = 0x4000;
}

void synth_set_tandy(int on) { S.tandy = on; }

void synth_chip(int b)
{
    b &= 0xFF;
    if (b & 0x80) {                     /* latch: 1 rrr dddd */
        S.latch = (b >> 4) & 7;
        int v = S.latch >> 1;
        if (S.latch & 1) S.att[v] = b & 15;
        else if (v < 3) S.period[v] = (S.period[v] & 0x3F0) | (b & 15);
        else { S.period[3] = b & 7; S.lfsr = 0x4000; }
    } else {                            /* data: 0 x dddddd, to the latched register */
        int v = S.latch >> 1;
        if (S.latch & 1) S.att[v] = b & 15;
        else if (v < 3) S.period[v] = (S.period[v] & 15) | ((b & 0x3F) << 4);
        else { S.period[3] = b & 7; S.lfsr = 0x4000; }
    }
}

void synth_speaker(int divisor)
{
    if (divisor < 0) { S.spk_on = 0; return; }
    if (divisor == 0) divisor = 65536;
    S.spk_on = 1;
    S.spk_period = S.rate * divisor / PIT_CLOCK / 2.0;
}

static int noise_bit(void)
{
    /* NCR 8496: white noise taps bits 1 and 5 of a 16-bit register
     * (MAME's ncr8496); periodic noise just goes round. */
    unsigned fb;
    if (S.period[3] & 4) fb = ((S.lfsr >> 1) ^ (S.lfsr >> 5)) & 1;
    else fb = S.lfsr & 1;
    S.lfsr = (S.lfsr >> 1) | (fb << 15);
    return S.lfsr & 1;
}

static double chip_sample(void)
{
    const double steps = CHIP_CLOCK / 16.0 / S.rate;    /* chip steps per sample (about 5) */
    double acc = 0;
    for (int v = 0; v < 4; v++) {
        int per;
        if (v < 3) per = S.period[v] ? S.period[v] : 0x400;
        else {
            int r = S.period[3] & 3;
            per = r == 3 ? (S.period[2] ? S.period[2] : 0x400) : (0x10 << r);
        }
        double left = steps, sum = 0;
        while (left > 0) {
            double take = S.count[v] < left ? S.count[v] : left;
            sum += take * S.out[v];
            left -= take;
            S.count[v] -= take;
            if (S.count[v] <= 0) {
                S.count[v] += per;
                if (v < 3) S.out[v] = -S.out[v];
                else if ((S.noise_flip ^= 1))   /* the register moves once a wave */
                    S.out[3] = noise_bit() ? 1 : -1;
            }
        }
        /* a divider of 1 or 0 can't be heard (it's above hearing): the
         * output sits still, as on the real chip */
        if (v < 3 && per <= 1) sum = steps;
        acc += sum / steps * S.vol[S.att[v]];
    }
    return acc;
}

static double speaker_sample(void)
{
    if (!S.spk_on) return 0;
    double sum = 0;
    for (int i = 0; i < SUB; i++) {
        S.spk_phase += 1.0 / SUB;
        while (S.spk_phase >= 2 * S.spk_period) S.spk_phase -= 2 * S.spk_period;
        sum += S.spk_phase < S.spk_period ? 1 : -1;
    }
    return sum / SUB * 0.2;
}

void synth_render(int16_t *out, int n)
{
    for (int i = 0; i < n; i++) {
        double s = S.tandy ? chip_sample() : speaker_sample();
        if (s > 1) s = 1;
        if (s < -1) s = -1;
        out[i] = (int16_t)(s * 32000);
    }
}
