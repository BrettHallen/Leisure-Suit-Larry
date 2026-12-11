/* resource.h - the AGI resource files (directories + VOL archives).
 *
 * LOGDIR, PICDIR, VIEWDIR and SNDDIR hold 3 bytes per resource number:
 * the top nibble is the VOL file, the other 20 bits the offset in it
 * (FF FF FF = none). Each resource in a VOL starts 12 34, vol, length (LE).
 * Nothing is compressed in this v2 game. See Original_IBM/docs/file-formats.md.
 */
#ifndef LSL_RESOURCE_H
#define LSL_RESOURCE_H

#include <stddef.h>
#include <stdint.h>

typedef enum { RES_LOGIC, RES_PICTURE, RES_VIEW, RES_SOUND, RES_KINDS } res_kind;

#define RES_MAX 256
#define AGIDATA_SIZE 8192

typedef struct {
    uint8_t vol;
    uint32_t offset;
    uint8_t present;
} res_entry;

typedef struct {
    char dir[4096];
    uint8_t *vol[3];
    size_t vol_len[3];
    res_entry entry[RES_KINDS][RES_MAX];
    int highest[RES_KINDS];          /* highest number + 1 in each directory */
    uint8_t *agidata;                /* AGIDATA.OVL: the interpreter's data segment */
    size_t agidata_len;
} agi_game;

/* Open a game folder. Returns 0, or -1 with a message in err. */
int game_open(agi_game *g, const char *dir, char *err, size_t errlen);
void game_close(agi_game *g);

/* Payload of one resource (points into the loaded VOL), or NULL. */
const uint8_t *game_resource(const agi_game *g, res_kind kind, int num, size_t *len);

/* Search a folder and up to two levels of subfolders for a game.
 * Writes the folder that holds it to out. Returns 0 if found. */
int game_find(const char *start, char *out, size_t outlen);

#endif
