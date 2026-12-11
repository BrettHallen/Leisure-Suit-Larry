/* sound.h - sound timing (see sound.c). */
#ifndef LSL_SOUND_H
#define LSL_SOUND_H

void sound_load(int n);
void sound_start(int n, int flag);
void sound_stop(void);
void sound_forget(void);
void sound_tick60(void);
int sound_playing(void);

#endif
