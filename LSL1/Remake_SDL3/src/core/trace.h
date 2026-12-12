/* trace.h - Sierra's trace window (see trace.c). */
#ifndef LSL_TRACE_H
#define LSL_TRACE_H

#include <stdint.h>

/* The box, for the renderer: x, w in 160ths, y, h in picture rows, as a
 * message box. Text rows top..bottom; the text goes in columns left..right
 * (used marks cells written, for any text that runs past the box). */
typedef struct {
    int open;
    int top, bottom, left, right;
    int x, y, w, h;
    char cells[25][41];
    uint8_t used[25][40];
} trace_box_t;
extern trace_box_t trace_box;
extern int trace_state;                     /* DS:1D06: 0 off, 1 on, 2 skipping */

void trace_init(void);
void trace_poll_shift(void);                /* AGI 59C1h: Scroll Lock */
const uint8_t *trace_on(const uint8_t *p);  /* action 95h */
void trace_logic_called(int n);             /* AGI 12E6h */
void trace_action(int cmd, const uint8_t *args);
void trace_test(int result, const uint8_t *test);

#endif
