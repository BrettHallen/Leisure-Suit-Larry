/* files.h - read the owner's game files from a folder.
 *
 * DOS file names may be upper or lower case on a modern disk, so every
 * lookup ignores case. Nothing here knows about SDL.
 */
#ifndef LSL_FILES_H
#define LSL_FILES_H

#include <stddef.h>
#include <stdint.h>

/* Read a whole file from dir, matching name without caring about case.
 * Returns a malloc'd buffer (caller frees) and sets *len, or NULL. */
uint8_t *file_read_ci(const char *dir, const char *name, size_t *len);

/* 1 if dir holds a file called name (any case). */
int file_exists_ci(const char *dir, const char *name);

/* Write a whole file. Returns 0 on success. */
int file_write(const char *path, const void *data, size_t len);

#endif
