/* sound.c - the AGI v2.917 sound player, run from the 60 Hz timer
 * interrupt (AGI 7ECFh start, 7F55h tick, 7FFAh stop, 802Ch note out,
 * 809Bh volume out).
 *
 * A SOUND resource starts with four offsets, one per voice (three tones and
 * the noise). Each voice is a list of 5-byte notes: duration in 60ths of a
 * second (2 bytes, low first), then the two bytes for the SN76496 sound
 * chip (the second is the latch byte with the low 4 bits of the divider,
 * the first holds the upper 6 bits), then the attenuation (low 4 bits,
 * 0 loud .. 15 off). FFFFh ends the voice.
 *
 * On a PCjr or Tandy the bytes go to the chip (port C0h) and all four
 * voices play. On a PC (machine type 0 or 8) only the first voice plays,
 * on the speaker: the timer divisor is the chip's divider times 12.
 * Each tone note starts a volume envelope (table at DS:17AE, one step per
 * tick, 80h ends it) and the sound volume v23 is added while it runs.
 * The game waits on the flag a sound sets when it ends, so when it ends is
 * part of the game.
 */
#include <string.h>
#include "agi.h"
#include "sound.h"
#include "save.h"

static uint8_t loaded[256];

typedef struct {
    const uint8_t *data;    /* sound resource */
    size_t len;
    size_t pos[4];          /* DS:177E next note of each voice */
    int dur[4];             /* DS:1786 ticks left of the current note */
    int active[4];          /* DS:178E */
    int env[4];             /* DS:1796 envelope step, -1 none */
    uint8_t att[4];         /* DS:179E 0 loud .. 15 silent */
    uint8_t env_att[4];     /* DS:179F the last envelope level */
    int voices;             /* DS:17FA / 2 */
    int left;               /* DS:17FC voices still playing */
} player;

static player P;
static int playing;         /* DS:124E */
static int done_flag;       /* DS:1260 */

void sound_forget(void) { memset(loaded, 0, sizeof loaded); }

void sound_load(int n)                                      /* AGI 505Eh */
{
    n &= 255;
    if (loaded[n]) return;
    script_add(3, n);                                       /* AGI 50A4h */
    if (!game_resource(G.game, RES_SOUND, n, NULL)) {
        agi_fail("sound %d is missing", n);
        return;
    }
    loaded[n] = 1;
}

/* The machine the player acts for: 0 PC, 8 PS/2 (speaker); 1 PCjr, 2 Tandy (chip). */
static int machine(void) { return G.machine; }
static int speaker(void) { return machine() == 0 || machine() == 8; }

static void out(int what, int value)
{
    if (G.host.sound) G.host.sound(G.host.ud, what, value);
}

/* AGI 802Ch: a note's two chip bytes (dh = latch byte, dl = data byte). */
static void note_out(int v, int dh, int dl, int stopping)
{
    if (speaker()) {
        if (stopping || P.att[v] == 15) { out(SOUND_SPEAKER_OFF, 0); return; }   /* AGI 8054h */
        int n = (dh & 0x0F) + ((dl & 0x3F) << 4);           /* AGI 8115h */
        out(SOUND_SPEAKER, n * 12);                         /* port 43h = B6h, 42h, 61h |= 3 */
        return;
    }
    out(SOUND_CHIP, dh);
    if ((dh & 0xE0) != 0xE0) out(SOUND_CHIP, dl);           /* not the noise */
}

static void stop_now(void)                                  /* AGI 7FFAh */
{
    if (speaker()) note_out(0, 0, 0, 1);
    else { out(SOUND_CHIP, 0x9F); out(SOUND_CHIP, 0xBF); out(SOUND_CHIP, 0xDF); out(SOUND_CHIP, 0xFF); }
    playing = 0;
    flag_set(done_flag);                                    /* AGI 7427h */
}

void sound_stop(void)                                       /* AGI 516Ch */
{
    if (playing) {
        playing = 0;
        flag_set(done_flag);
        stop_now();
    }
}

void sound_start(int n, int flag)                           /* AGI 510Bh */
{
    size_t len;
    sound_stop();
    done_flag = flag;
    flag_reset(flag);
    n &= 255;
    if (!loaded[n]) { agi_fail("sound %d isn't loaded", n); return; }   /* error 9 */
    P.data = game_resource(G.game, RES_SOUND, n, &len);
    P.len = len;
    for (int v = 0; v < 4; v++) {                           /* AGI 7ECFh */
        P.pos[v] = len >= 8 ? (size_t)(P.data[v * 2] | (P.data[v * 2 + 1] << 8)) : len;
        P.dur[v] = 1;
        P.active[v] = -1;
        P.env[v] = -1;
    }
    if (speaker()) { P.voices = 1; P.left = 1; }
    else { P.voices = 4; P.left = 4; }
    playing = 1;
}

/* AGI 809Bh: the voice's volume, through the envelope. */
static void volume_out(int v)
{
    static const uint8_t latch[4] = { 0x90, 0xB0, 0xD0, 0xF0 };    /* DS:17F2 */
    if (machine() == 0 && P.att[v] == 15) out(SOUND_SPEAKER_OFF, 0);
    int al = P.att[v];
    if (al != 15) {
        if (P.env[v] >= 0) {
            int ah = (int8_t)G.ds[0x17AE + P.env[v]];       /* DS:17AE */
            if ((G.ds[0x17AE + P.env[v]]) == 0x80) {
                P.env[v] = -1;
                P.att[v] = P.env_att[v];                    /* (the volume no longer counts) */
                al = P.att[v];
            } else {
                P.env[v]++;
                al += ah;
                if (al < 0) al = 0;
                if (al > 15) al = 15;
                P.env_att[v] = (uint8_t)al;
                al = (al & 15) + G.var[V_VOLUME];           /* v23 */
                if (al > 15) al = 15;
            }
        }
        if (machine() == 2 && al < 8) al += 2;              /* AGI 80FDh: Tandy */
    }
    if (!speaker()) out(SOUND_CHIP, latch[v] | (al & 15));
}

void sound_tick60(void)                                     /* AGI 7F55h */
{
    if (!playing) return;
    if (!flag_isset(F_SOUND)) { stop_now(); return; }
    for (int v = 0; v < P.voices; v++) {
        if (!P.active[v]) continue;
        if (--P.dur[v] != 0) { volume_out(v); continue; }
        if (v != 3) P.env[v] = 0;
        size_t q = P.pos[v];
        int d = (q + 1 < P.len) ? (P.data[q] | (P.data[q + 1] << 8)) : 0xFFFF;
        if (d == 0xFFFF) {
            P.left--;
            P.active[v] = 0;
            P.att[v] = 15;
            volume_out(v);
            continue;
        }
        P.dur[v] = d;
        int dl = 0, dh = 0;
        if (q + 5 <= P.len) {
            dl = P.data[q + 2];
            dh = P.data[q + 3];
            P.att[v] = P.data[q + 4] & 0x0F;
        }
        P.pos[v] = q + 5;
        note_out(v, dh, dl, 0);
        volume_out(v);
    }
    if (P.left == 0) stop_now();
}

int sound_playing(void) { return playing; }
