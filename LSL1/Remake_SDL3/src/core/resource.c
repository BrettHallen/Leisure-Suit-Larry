/* resource.c - load directories and VOL files (see resource.h). */
#include "resource.h"
#include "files.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef _WIN32
#include <dirent.h>
#include <sys/stat.h>
#endif

static const char *DIR_NAMES[RES_KINDS] = { "LOGDIR", "PICDIR", "VIEWDIR", "SNDDIR" };

/* Files the remake needs from the owner's copy. */
static const char *REQUIRED[] = {
    "LOGDIR", "PICDIR", "VIEWDIR", "SNDDIR", "VOL.0", "VOL.1", "VOL.2",
    "OBJECT", "WORDS.TOK", "AGIDATA.OVL", NULL
};

void game_close(agi_game *g)
{
    int i;
    for (i = 0; i < 3; i++)
        free(g->vol[i]);
    free(g->agidata);
    memset(g, 0, sizeof *g);
}

int game_open(agi_game *g, const char *dir, char *err, size_t errlen)
{
    int k, i;
    memset(g, 0, sizeof *g);
    snprintf(g->dir, sizeof g->dir, "%s", dir);

    for (i = 0; REQUIRED[i]; i++) {
        if (!file_exists_ci(dir, REQUIRED[i])) {
            snprintf(err, errlen, "%s is missing from %s", REQUIRED[i], dir);
            return -1;
        }
    }
    for (i = 0; i < 3; i++) {
        char name[8];
        snprintf(name, sizeof name, "VOL.%d", i);
        g->vol[i] = file_read_ci(dir, name, &g->vol_len[i]);
        if (!g->vol[i]) {
            snprintf(err, errlen, "could not read %s", name);
            game_close(g);
            return -1;
        }
    }
    for (k = 0; k < RES_KINDS; k++) {
        size_t len, n;
        uint8_t *d = file_read_ci(dir, DIR_NAMES[k], &len);
        if (!d) {
            snprintf(err, errlen, "could not read %s", DIR_NAMES[k]);
            game_close(g);
            return -1;
        }
        for (n = 0; n < len / 3 && n < RES_MAX; n++) {
            const uint8_t *e = d + n * 3;
            res_entry *r = &g->entry[k][n];
            if (e[0] == 0xFF && e[1] == 0xFF && e[2] == 0xFF)
                continue;
            r->vol = e[0] >> 4;
            r->offset = ((uint32_t)(e[0] & 0x0F) << 16) | (e[1] << 8) | e[2];
            r->present = r->vol < 3;
            g->highest[k] = (int)n + 1;
        }
        free(d);
    }
    g->agidata = file_read_ci(dir, "AGIDATA.OVL", &g->agidata_len);
    if (!g->agidata || g->agidata_len < AGIDATA_SIZE) {
        snprintf(err, errlen, "AGIDATA.OVL is missing or too short");
        game_close(g);
        return -1;
    }
    return 0;
}

const uint8_t *game_resource(const agi_game *g, res_kind kind, int num, size_t *len)
{
    const res_entry *r;
    const uint8_t *v;
    size_t ofs, n;

    if (kind < 0 || kind >= RES_KINDS || num < 0 || num >= RES_MAX)
        return NULL;
    r = &g->entry[kind][num];
    if (!r->present)
        return NULL;
    v = g->vol[r->vol];
    ofs = r->offset;
    if (ofs + 5 > g->vol_len[r->vol] || v[ofs] != 0x12 || v[ofs + 1] != 0x34 || v[ofs + 2] != r->vol)
        return NULL;
    n = v[ofs + 3] | (v[ofs + 4] << 8);
    if (ofs + 5 + n > g->vol_len[r->vol])
        return NULL;
    if (len) *len = n;
    return v + ofs + 5;
}

static int looks_like_game(const char *dir)
{
    return file_exists_ci(dir, "LOGDIR") && file_exists_ci(dir, "VOL.0") && file_exists_ci(dir, "AGIDATA.OVL");
}

#ifdef _WIN32
#include <windows.h>
static int find_rec(const char *dir, int depth, char *out, size_t outlen)
{
    char pat[4096];
    WIN32_FIND_DATAA fd;
    HANDLE h;
    if (looks_like_game(dir)) {
        snprintf(out, outlen, "%s", dir);
        return 0;
    }
    if (depth == 0)
        return -1;
    snprintf(pat, sizeof pat, "%s\\*", dir);
    h = FindFirstFileA(pat, &fd);
    if (h == INVALID_HANDLE_VALUE)
        return -1;
    do {
        if ((fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) && fd.cFileName[0] != '.') {
            char sub[4096];
            snprintf(sub, sizeof sub, "%s\\%s", dir, fd.cFileName);
            if (find_rec(sub, depth - 1, out, outlen) == 0) {
                FindClose(h);
                return 0;
            }
        }
    } while (FindNextFileA(h, &fd));
    FindClose(h);
    return -1;
}
#else
static int find_rec(const char *dir, int depth, char *out, size_t outlen)
{
    DIR *d;
    struct dirent *e;
    int rc = -1;
    if (looks_like_game(dir)) {
        snprintf(out, outlen, "%s", dir);
        return 0;
    }
    if (depth == 0 || !(d = opendir(dir)))
        return -1;
    while (rc != 0 && (e = readdir(d)) != NULL) {
        char sub[4096];
        struct stat st;
        if (e->d_name[0] == '.')
            continue;
        snprintf(sub, sizeof sub, "%s/%s", dir, e->d_name);
        if (stat(sub, &st) == 0 && S_ISDIR(st.st_mode))
            rc = find_rec(sub, depth - 1, out, outlen);
    }
    closedir(d);
    return rc;
}
#endif

int game_find(const char *start, char *out, size_t outlen)
{
    return find_rec(start, 2, out, outlen);
}
