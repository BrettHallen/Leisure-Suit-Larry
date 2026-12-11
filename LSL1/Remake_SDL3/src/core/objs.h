/* objs.h - animated objects (see objs.c). */
#ifndef LSL_OBJS_H
#define LSL_OBJS_H

#include "agi.h"
#include "view.h"

extern agi_view views[256];
extern uint8_t view_loaded[256];

void objs_init(void);
int priority_of_row(int y);
int view_load(int n);
void view_discard(int n);
void views_forget(void);

void obj_set_view(agi_obj *o, int n);
void obj_set_loop(agi_obj *o, int n);
void obj_set_cel(agi_obj *o, int n);
void obj_fix_position(agi_obj *o);
void obj_draw(agi_obj *o);
void obj_erase(agi_obj *o);
void obj_draw_cel(agi_obj *o);
void obj_stop_update(agi_obj *o);
void obj_start_update(agi_obj *o);
void obj_animate(int n);
void obj_motion_move(agi_obj *o);
void obj_move_done(agi_obj *o);
void obj_add_to_pic(agi_obj *o);
int direction_to(int x, int y, int tx, int ty, int step);
void obj_pack(const agi_obj *o, uint8_t *rec);         /* the 2Bh-byte saved record */
void obj_unpack(agi_obj *o, const uint8_t *rec);

void objs_unanimate_all(void);
void objs_erase_all(void);
void objs_draw_all(void);
void objs_note_moves_all(void);
void objs_forget(void);
void objs_motion(void);
void objs_animate(void);

#endif
