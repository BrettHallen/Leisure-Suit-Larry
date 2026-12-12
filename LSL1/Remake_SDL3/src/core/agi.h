/* agi.h - the interpreter's state: a C port of Sierra's AGI v2.917.
 *
 * The 1987 interpreter keeps nearly everything in its data segment
 * (AGIDATA.OVL). The names below follow what each piece is for; the
 * comment after each gives where the original keeps it (DS:xxxx), so the
 * port can be compared with the disassembly and with agisim.py dumps.
 * Code addresses (AGI xxxxh) are offsets in the AGI code segment; the AGI
 * file offset is 200h more. See Original_IBM/docs/interpreter.md.
 */
#ifndef LSL_AGI_H
#define LSL_AGI_H

#include <stddef.h>
#include <stdint.h>
#include "resource.h"
#include "drvtab.h"
#include "picture.h"

#define AGI_MAX_OBJS 256

/* Animated object ("screen object"), 2Bh bytes in the original. The byte
 * offsets are kept in the comments because agisim.py dumps the raw records. */
typedef struct {
    uint8_t step_time;      /* +00 */
    uint8_t step_count;     /* +01 counts down to the next move */
    uint8_t num;            /* +02 */
    int16_t x, y;           /* +03 +05 bottom-left corner */
    uint8_t view;           /* +07 */
    int view_ofs;           /* +08 pointer to the view (here: resource number + 1, 0 = none) */
    uint8_t loop;           /* +0A */
    uint8_t loop_count;     /* +0B */
    int loop_ofs;           /* +0C offset of the loop in the view */
    uint8_t cel;            /* +0E */
    uint8_t cel_count;      /* +0F */
    int cel_ofs;            /* +10 offset of the cel in the view (0 = none) */
    int prev_cel_ofs;       /* +12 cel drawn last time */
    int blit;               /* +14 saved background (index + 1, 0 = none) */
    int16_t prev_x, prev_y; /* +16 +18 */
    int16_t xsize, ysize;   /* +1A +1C of the current cel */
    uint8_t step_size;      /* +1E */
    uint8_t cycle_time;     /* +1F */
    uint8_t cycle_count;    /* +20 */
    uint8_t dir;            /* +21 0 none, 1 up, then clockwise to 8 */
    uint8_t motion;         /* +22 0 normal, 1 wander, 2 follow ego, 3 move to */
    uint8_t cycle;          /* +23 0 normal, 1 end of loop, 2 reverse loop, 3 reverse */
    uint8_t priority;       /* +24 */
    uint16_t flags;         /* +25 OF_ below */
    uint8_t parm[4];        /* +27..+2A motion and cycling parameters */
} agi_obj;

/* agi_obj.flags (+25) */
#define OF_DRAWN        0x0001
#define OF_IGNORE_BLOCK 0x0002
#define OF_FIXED_PRI    0x0004
#define OF_IGNORE_HORIZ 0x0008
#define OF_UPDATE       0x0010
#define OF_CYCLING      0x0020
#define OF_ANIMATED     0x0040
#define OF_BLOCKED      0x0080
#define OF_WATER_ONLY   0x0100
#define OF_IGNORE_OBJS  0x0200
#define OF_REPOSITIONED 0x0400
#define OF_LAND_ONLY    0x0800
#define OF_NO_ADVANCE   0x1000   /* cel was just set: don't advance it this time */
#define OF_FIX_LOOP     0x2000
#define OF_STOPPED      0x4000   /* didn't move last update */

/* System flags and variables (AGI Specs names). */
enum {
    V_ROOM = 0, V_PREV_ROOM, V_EGO_EDGE, V_SCORE, V_OBJ_TOUCH, V_OBJ_EDGE, V_EGO_DIR,
    V_MAX_SCORE, V_FREE_MEM, V_UNKNOWN_WORD, V_CYCLE_DELAY, V_SECONDS, V_MINUTES,
    V_HOURS, V_DAYS, V_JOY_SENS, V_EGO_VIEW, V_ERROR, V_ERROR_INFO, V_KEY,
    V_COMPUTER, V_WINDOW_TIME, V_SOUND_TYPE, V_VOLUME, V_INPUT_LEN, V_SEL_ITEM, V_MONITOR
};
enum {
    F_EGO_WATER = 0, F_EGO_HIDDEN, F_INPUT, F_EGO_TRIGGER, F_PARSED, F_NEW_ROOM,
    F_RESTART, F_SCRIPT_BLOCKED, F_JOY_SENS, F_SOUND, F_TRACE, F_LOGIC0_FIRST,
    F_RESTORED, F_INV_SELECT, F_MENU, F_NO_CLOSE
};

/* A logic resource while it is loaded (the original's 10-byte record). */
typedef struct {
    int loaded;             /* kept by load.logics (else loaded just for a call) */
    int order;              /* when it was loaded: its place in the list at DS:096F */
    const uint8_t *data;    /* the resource */
    size_t len;
    const uint8_t *code;    /* +04 start of the bytecode */
    const uint8_t *scan;    /* +06 where running starts (set.scan.start) */
    int nmsgs;              /* +03 */
    char *msgs;             /* decrypted copy of the message area */
    const char *msg[256];   /* message n (1-based), NULL if none */
} agi_logic;

/* What the interpreter needs from the machine it runs on. The SDL app gives
 * real keys, time and a window; the headless tools replay what agisim.py
 * recorded so the two can be compared cycle by cycle. */
typedef struct {
    /* BIOS keyboard (int 16h): key waiting? / read one (scan << 8 | ascii). */
    int (*key_ready)(void *ud);
    int (*key_read)(void *ud);
    /* BIOS time of day (int 1Ah), used once to seed the random numbers. */
    uint16_t (*bios_ticks)(void *ud);
    /* Called while the interpreter waits (cycle wait, message boxes): the
     * host sleeps until the next 1/20 s and calls agi_tick(), and shows the
     * screen. busy is 0 in the cycle wait, 1 in any other wait. */
    void (*wait)(void *ud, int busy);
    /* What the sound player writes to the hardware (sound.c):
     *   SOUND_CHIP (port C0h): one byte for the SN76496 sound chip
     *   SOUND_SPEAKER (port 42h): the PC speaker on, at timer divisor value
     *   SOUND_SPEAKER_OFF (port 61h): the PC speaker off
     * May be NULL. */
    void (*sound)(void *ud, int what, int value);
    /* A message box was shown (for tests and the log). May be NULL. */
    void (*message)(void *ud, const char *text);
    /* BIOS shift state (int 16h ah=2); only bit 10h, Scroll Lock, is used
     * (the trace window, trace.c). May be NULL. */
    int (*shift_state)(void *ud);
    void *ud;
} agi_host;

/* One input event (the original's 4-byte queue entries at DS:11B2). */
typedef struct { uint16_t type, value; } agi_event;
enum { EV_KEY = 1, EV_DIR = 2, EV_CONTROLLER = 3 };
enum { SOUND_CHIP = 0xC0, SOUND_SPEAKER = 0x42, SOUND_SPEAKER_OFF = 0x61 };

typedef struct {
    agi_game *game;
    drv_tables tables;
    agi_host host;
    const uint8_t *ds;              /* AGIDATA.OVL, for the original's tables */

    uint8_t var[256];               /* DS:0009 */
    uint8_t flag[256];              /* DS:0109 as bits; here one byte each */

    agi_obj obj[AGI_MAX_OBJS];      /* DS:0963..0965 */
    int nobjs;                      /* from OBJECT byte 2 */

    /* Inventory items (OBJECT file): name and room; 0FFh = carried. */
    int nitems;
    uint8_t item_room[256];
    const char *item_name[256];
    uint8_t *object_file;           /* decrypted OBJECT */
    size_t object_file_len;

    agi_logic logic[256];
    agi_logic *cur;                 /* DS:0979 */

    /* Input events (DS:11B2..1202, 20 entries) and controllers (DS:1210). */
    agi_event events[20];
    int ev_head, ev_tail;           /* DS:1204 read, DS:1202 write */
    uint8_t controller[50];
    uint16_t key_map[39][2];        /* set.key: DS:0145 key, controller */

    /* Parsed words of the last input line (DS:0C73) and their count (DS:0C9B). */
    uint16_t words[10];
    int nwords;

    char strings[24][40];           /* s0..s23 */

    /* Picture buffer: colour low nibble, priority high nibble (seg [DS:1365]). */
    uint8_t pic[PIC_W * PIC_H];
    /* Hercules only: the screen's dot patterns (seg [DS:1369], see herc.h)
     * and HGC_FONT (16x12 letters, 24 bytes each). */
    uint8_t herc[PIC_H * 2 * 80];
    uint8_t *herc_font;
    size_t herc_font_len;

    int player_control;             /* DS:0139: 1 = keys move ego */
    int horizon;                    /* DS:012D */
    int input_enabled;              /* DS:05D3 */
    int dir_keys_mode;              /* DS:1126: 2 = number keys also move ego */
    uint32_t ticks;                 /* DS:0129 (dword) 1/20 s since start */
    int cycle_ticks;                /* DS:177A */
    int clock_frac;                 /* DS:177C */
    int clock_paused;               /* DS:0615 */
    uint16_t rand_seed;             /* DS:1707 */
    int no_update;                  /* DS:174D: skip animating (set while a menu or box is up?) */

    int block_on;                   /* DS:013D */
    int block[4];                   /* DS:0131..0137 x1 y1 x2 y2 */
    int picture;                    /* DS:013B picture last drawn */
    int display_type;               /* DS:1128 */
    int machine;                    /* DS:1126: 0 PC, 1 PCjr, 2 Tandy, 8 PS/2 */
    int text_mode;                  /* DS:174D: text.screen is on */
    int show_priority;              /* show.pri.screen is showing */
    int shake;
    int script_size, script_count;  /* DS:0141, DS:0143 */
    int script_pushed;              /* DS:05E1 push.script */
    agi_obj scratch;                /* DS:0EAC: used by add.to.pic */
    const uint8_t *words_tok;       /* WORDS.TOK (DS:0C9D) */
    size_t words_tok_len;
    int tick60;                     /* DS:1845 counts 60 Hz ticks down to the next 20 Hz one */

    int trace_logic;                /* DS:1D08 trace.info: loaded with every room */
    int trace_top, trace_height;    /* DS:1CFE, DS:1D00 */
    int have_key_reads;             /* have.key event reads this cycle (see logic.c) */
    int extra_credit;               /* remake addition: the remake's credit after version (host sets it) */
    int quiz_cheat;                 /* remake addition: X answers the age quiz (host sets it) */
    int quit;                       /* set by quit */
    char error[200];                /* set when the port hits something it doesn't do yet */
} agi_state;

extern agi_state G;

/* display_type is v26: 0 CGA composite, 1 CGA RGB, 2 Hercules, 3 EGA. */
/* The machine type agi_init starts with (0 PC, default; 2 Tandy for tests). */
extern int agi_start_machine;
int agi_init(agi_game *game, const agi_host *host, int display_type, char *err, size_t errlen);
/* Load HGC_FONT (the Hercules letters) if it isn't yet. 0 if it's missing. */
int agi_herc_font(void);
void agi_reset(void);
/* Run one interpreter cycle (the body of the main loop at AGI 015Bh). */
void agi_cycle(void);
/* One 1/20 s timer tick (int 1Ch at AGI 8485h): the clock and the keyboard. */
void agi_tick(void);
/* One 60 Hz timer interrupt (AGI 845Ah): sound, and every third one agi_tick(). */
void agi_tick60(void);
/* Wait for the host's next timer tick (busy: not the cycle wait). */
void agi_wait(int busy);

/* flags (AGI 7427h set, 742Dh reset, 7435h toggle, 743Bh test) */
static inline void flag_set(int n) { G.flag[n & 255] = 1; }
static inline void flag_reset(int n) { G.flag[n & 255] = 0; }
static inline void flag_toggle(int n) { G.flag[n & 255] ^= 1; }
static inline int flag_isset(int n) { return G.flag[n & 255]; }

static inline uint16_t ds16(int ofs) { return (uint16_t)(G.ds[ofs] | (G.ds[ofs + 1] << 8)); }

uint8_t agi_random(void);           /* AGI 70F9h */
void agi_fail(const char *fmt, ...);

/* logic.c */
int logic_call(int n);              /* AGI 12AEh: 0 if the room changed */
int logic_load(int n);              /* AGI 117Dh (load.logics) */
int logic_load_unrecorded(int n);   /* AGI 119Ah */
void logic_unload(int n);           /* AGI 143Ch */
const char *logic_msg(int n);       /* message n of the running logic */
int event_push(int type, int value);/* AGI 44A9h */
agi_event *event_get(void);         /* AGI 44F9h */
int event_key(void);                /* AGI 459Eh: key, 0 none, -1 other event */
void event_numpad(agi_event *e);    /* AGI 46E8h: Tandy number pad keys as directions */
agi_event *text_wait_event(void);   /* AGI 4529h (text.c): wait for any event */

#endif
