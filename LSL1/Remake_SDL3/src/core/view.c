/* view.c - parse and decode views (see view.h). */
#include "view.h"

#include <string.h>

static unsigned rd16(const uint8_t *p) { return p[0] | (p[1] << 8); }

int view_parse(agi_view *v, const uint8_t *d, size_t len)
{
    int l, c;
    unsigned desc;

    memset(v, 0, sizeof *v);
    v->data = d; v->len = len;
    if (len < 5)
        return -1;
    v->nloops = d[2];
    if (v->nloops > VIEW_MAX_LOOPS || 5 + 2 * (size_t)v->nloops > len)
        return -1;
    desc = rd16(d + 3);
    if (desc && desc < len && memchr(d + desc, 0, len - desc))
        v->description = (const char *)d + desc;

    for (l = 0; l < v->nloops; l++) {
        unsigned lo = rd16(d + 5 + 2 * l);
        view_loop *vl = &v->loop[l];
        if (lo >= len)
            return -1;
        vl->ncels = d[lo];
        if (vl->ncels > VIEW_MAX_CELS || lo + 1 + 2 * (size_t)vl->ncels > len)
            return -1;
        for (c = 0; c < vl->ncels; c++) {
            unsigned co = lo + rd16(d + lo + 1 + 2 * c);
            view_cel *cel = &vl->cel[c];
            uint8_t tm;
            if (co + 3 > len)
                return -1;
            cel->w = d[co]; cel->h = d[co + 1];
            tm = d[co + 2];
            cel->key = tm & 0x0F;
            cel->mirrored = (tm & 0x80) && (((tm >> 4) & 7) != l);
            cel->offset = (uint16_t)co;
        }
    }
    return 0;
}

void view_decode_cel(const agi_view *v, int loop, int cel, uint8_t *out, uint8_t *run_pos)
{
    const view_cel *c = &v->loop[loop].cel[cel];
    size_t p = c->offset + 3u;
    int x, y;

    memset(out, c->key, (size_t)c->w * c->h);
    if (run_pos)
        memset(run_pos, 0, (size_t)c->w * c->h);
    for (y = 0; y < c->h; y++) {
        x = 0;
        while (p < v->len) {
            uint8_t b = v->data[p++];
            int col = b >> 4, n = b & 0x0F;
            if (b == 0)
                break;
            for (int i = 0; i < n; i++, x++) {
                if (x < c->w) {
                    out[y * c->w + x] = (uint8_t)col;
                    if (run_pos)
                        run_pos[y * c->w + x] = (uint8_t)i;
                }
            }
        }
    }
    if (c->mirrored) {
        /* The interpreter flips the cel data in memory before drawing. */
        for (y = 0; y < c->h; y++) {
            uint8_t *row = out + y * c->w;
            for (x = 0; x < c->w / 2; x++) {
                uint8_t t = row[x];
                row[x] = row[c->w - 1 - x];
                row[c->w - 1 - x] = t;
            }
            if (run_pos) {
                int i = 0;
                for (x = 0; x < c->w; x++) {
                    if (x == 0 || row[x] != row[x - 1] || i == 15)
                        i = 0;
                    run_pos[y * c->w + x] = (uint8_t)i++;
                }
            }
        }
    }
}
