/* save.h - saved games in the original's file format (see save.c). */
#ifndef LSL_SAVE_H
#define LSL_SAVE_H

#include <stdint.h>

/* The folder that stands for drive C: of the original's DOS machine. The
 * game's own directory there is \SIERRA (a "sierra" folder inside it),
 * which is where the save screens look first. Made if it isn't there. */
void save_set_folder(const char *path);
const char *save_folder(void);

void save_init(void);                       /* at start-up (agi_init) */

/* The script: every resource load, draw and discard since the room began,
 * which restoring a game replays (DS:16FD, AGI 6FEAh). */
void script_add(int type, int n);           /* AGI 6FEAh */
void script_reset(void);                    /* AGI 6FB5h (new.room) */
void script_set_size(int n);                /* script.size, AGI 70A3h */
void script_recording(int on);              /* AGI 6F97h off, 6FA6h on */
void script_push(void);                     /* push.script, AGI 70C4h */
void script_pop(void);                      /* pop.script, AGI 70D6h */
int script_count(void);
const uint8_t *script_entry(int i);         /* 2 bytes: type, number */

/* The 97Dh table of loaded logics and where each starts running. */
void save_logic_snapshot(void);              /* remake: before game_reload on Alt+G */
void save_logic_scan(int n);                /* AGI 13A5h */

void game_id_set(const char *id);           /* set.game.id, AGI 0E7Eh */

/* save.game (AGI 2753h) and restore.game (AGI 2512h). restore returns 1 if
 * a game was restored (the logic stops there). */
void save_game(void);
int restore_game(void);

#endif
