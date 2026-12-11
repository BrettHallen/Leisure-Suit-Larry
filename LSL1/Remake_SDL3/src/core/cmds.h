/* cmds.h - the logic commands (actions), see cmds.c. */
#ifndef LSL_CMDS_H
#define LSL_CMDS_H

#include <stdint.h>
#include "objs.h"

/* Run action op with its arguments at p. Returns where the script goes on,
 * or NULL to stop the logic (new.room, or a call that changed rooms). */
const uint8_t *cmd_run(int op, const uint8_t *p);
const char *cmd_name(int op);

/* Pictures (AGI 4A16h..4BAAh). */
void pictures_forget(void);
int picture_on_screen(void);   /* show.pic has put the picture on the screen */

/* Remake: change the display (v26: 0 CGA composite, 1 CGA RGB, 2 Hercules,
 * 3 EGA) mid-game and draw the room again. Call between cycles. */
void game_set_display(int display_type);
void game_set_machine(int machine);       /* remake: Alt+S, 0 PC or 2 Tandy */

#endif
