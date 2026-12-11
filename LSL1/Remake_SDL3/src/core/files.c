/* files.c - case-insensitive file reading (see files.h). */
#include "files.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <ctype.h>

#ifdef _WIN32
#include <windows.h>
#else
#include <dirent.h>
#endif

#ifndef _WIN32
static int same_ci(const char *a, const char *b)
{
    while (*a && *b) {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b))
            return 0;
        a++, b++;
    }
    return *a == *b;
}
#endif

/* Find the real spelling of name inside dir. Writes the full path to out. */
static int find_ci(const char *dir, const char *name, char *out, size_t outlen)
{
    int found = 0;
#ifdef _WIN32
    /* Windows file names already ignore case. */
    snprintf(out, outlen, "%s\\%s", dir, name);
    found = GetFileAttributesA(out) != INVALID_FILE_ATTRIBUTES;
#else
    DIR *d = opendir(dir);
    struct dirent *e;
    if (!d)
        return 0;
    while ((e = readdir(d)) != NULL) {
        if (same_ci(e->d_name, name)) {
            snprintf(out, outlen, "%s/%s", dir, e->d_name);
            found = 1;
            break;
        }
    }
    closedir(d);
#endif
    return found;
}

int file_exists_ci(const char *dir, const char *name)
{
    char path[4096];
    return find_ci(dir, name, path, sizeof path);
}

uint8_t *file_read_ci(const char *dir, const char *name, size_t *len)
{
    char path[4096];
    FILE *f;
    long n;
    uint8_t *buf;

    if (!find_ci(dir, name, path, sizeof path))
        return NULL;
    f = fopen(path, "rb");
    if (!f)
        return NULL;
    if (fseek(f, 0, SEEK_END) != 0 || (n = ftell(f)) < 0 || fseek(f, 0, SEEK_SET) != 0) {
        fclose(f);
        return NULL;
    }
    buf = malloc(n ? (size_t)n : 1);
    if (buf && fread(buf, 1, (size_t)n, f) != (size_t)n) {
        free(buf);
        buf = NULL;
    }
    fclose(f);
    if (buf)
        *len = (size_t)n;
    return buf;
}

int file_write(const char *path, const void *data, size_t len)
{
    FILE *f = fopen(path, "wb");
    int ok;
    if (!f)
        return -1;
    ok = fwrite(data, 1, len, f) == len;
    return (fclose(f) == 0 && ok) ? 0 : -1;
}
