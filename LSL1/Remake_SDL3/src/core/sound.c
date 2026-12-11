/* sound.c - sound timing: a port of the AGI v2.917 sound player that runs
 * from the 60 Hz timer interrupt (AGI 7ECFh start, 7F55h tick, 7FFAh stop).
 * The game waits on the flag a sound sets when it ends, so when it ends is
 * part of the game. On a PC (machine type 0 or 8) only the first voice
 * plays and counts; on a PCjr or Tandy all four do. Making the sound itself
 * is step 5; this file only keeps time and tells the player what to play.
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
    int freq[4];            /* DS:1796 */
    int att[4];             /* DS:179E 0 loud .. 15 silent */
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

static void stop_now(void)                                  /* AGI 7FFAh */
{
    for (int v = 0; v < 4; v++) P.att[v] = 15;
    playing = 0;
    flag_set(done_flag);
    if (G.host.sound) G.host.sound(G.host.ud, -1, 0, 15);
}

void sound_stop(void)                                       /* AGI 516Ch */
{
    if (playing) {
        playing = 0;
        flag_set(done_flag);
        stop_now();
    }
}

static int pc_speaker(void) { return G.machine == 0 || G.machine == 8; }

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
        P.freq[v] = -1;
    }
    if (pc_speaker()) { P.voices = 1; P.left = 1; }
    else { P.voices = 4; P.left = 4; }
    playing = 1;
}

static void voice_out(int v)                                /* AGI 809Bh */
{
    if (G.host.sound) G.host.sound(G.host.ud, v, P.freq[v], P.att[v]);
}

void sound_tick60(void)                                     /* AGI 7F55h */
{
    if (!playing) return;
    if (!flag_isset(F_SOUND)) { stop_now(); return; }
    for (int v = 0; v < P.voices; v++) {
        if (!P.active[v]) continue;
        if (--P.dur[v] != 0) { voice_out(v); continue; }
        if (v != 3) P.freq[v] = 0;
        size_t q = P.pos[v];
        int d = (q + 1 < P.len) ? (P.data[q] | (P.data[q + 1] << 8)) : 0xFFFF;
        if (d == 0xFFFF) {
            P.left--;
            P.active[v] = 0;
            P.att[v] = 15;
            voice_out(v);
            continue;
        }
        P.dur[v] = d;
        if (q + 5 <= P.len) {
            P.freq[v] = P.data[q + 2] | (P.data[q + 3] << 8);
            P.att[v] = P.data[q + 4] & 0x0F;
        }
        P.pos[v] = q + 5;
        voice_out(v);
    }
    if (P.left == 0) stop_now();
}

int sound_playing(void) { return playing; }
