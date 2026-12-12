/* save.c - saved games in the original's file format.
 *
 * A saved game is what AGI v2.917 writes at AGI 2753h:
 *   31 bytes   the description the player typed (DS:1C62)
 *   then five blocks, each a 2-byte length (low byte first) and the bytes:
 *   1. DS:0002..05E2: game id, variables, flags, clock, horizon, block,
 *      key map, strings, text settings and more
 *   2. the animated objects, 2Bh bytes each
 *   3. the OBJECT file after its 3-byte header (decrypted), with the room
 *      each inventory item is in
 *   4. the script: every resource load, draw and discard since the room
 *      began, 2 bytes each (type, number)
 *   5. the loaded logics and where each starts running, 4 bytes each,
 *      ended by FFFFh (from the 97Dh table, AGI 1364h)
 * Restoring reads them back and replays the script (AGI 6755h, cmds.c).
 *
 * The save and restore screens are a port of AGI 851Eh..8BC6h. The
 * original's DOS machine is pretend: drive C: is a folder the host picks
 * (save_set_folder) and the current directory is its top, C:\. (On a PC
 * the current directory is the one the game was installed in, usually
 * \SIERRA; Brett chose the top of the folder, like the Next remake.)
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#ifdef _WIN32
#include <direct.h>
#define make_dir(p) _mkdir(p)
#else
#define make_dir(p) mkdir(p, 0777)
#endif
#include "agi.h"
#include "objs.h"
#include "save.h"
#include "sound.h"
#include "text.h"

void game_reload(void);         /* cmds.c, AGI 6755h */

#define DS_SIZE 0x5E3           /* block 1 is DS:0002..05E2 */
static uint8_t ds_img[DS_SIZE]; /* the parts the port doesn't keep itself come from here */

static uint8_t script_buf[512]; /* DS:16FD (allocated once, by the first script.size) */
static int script_alloc;
static int recording;           /* DS:1703 */
static uint8_t logic_tab[1028]; /* DS:097D */

static char root[1024] = "saves";
static const char cwd[] = "";           /* what int 21h 47h says: C:\ */

static char dir_dos[32];        /* DS:1958 the directory the player typed */
static char desc[32];           /* DS:1C62 */
static char file_dos[64];       /* DS:1C82 */

static void put16(uint8_t *b, int v) { b[0] = (uint8_t)v; b[1] = (uint8_t)(v >> 8); }
static int get16(const uint8_t *b) { return b[0] | (b[1] << 8); }
static const char *ds_str(int ofs) { return (const char *)G.ds + ofs; }

/* ---- start-up and folders ---- */

void save_set_folder(const char *path)
{
    snprintf(root, sizeof root, "%s", path && path[0] ? path : "saves");
    size_t n = strlen(root);
    while (n > 1 && (root[n - 1] == '/' || root[n - 1] == '\\')) root[--n] = 0;
    make_dir(root);
}

const char *save_folder(void) { return root; }

void save_init(void)
{
    memcpy(ds_img, G.ds, DS_SIZE);
    memcpy(logic_tab, G.ds + 0x097D, sizeof logic_tab);
    memset(script_buf, 0, sizeof script_buf);
    script_alloc = 0;
    recording = G.ds[0x1703];
    G.script_size = ds16(0x0141);
    G.script_count = 0;
    G.script_pushed = 0;
    dir_dos[0] = 0;
}

/* ---- the script ---- */

void script_add(int type, int n)                            /* AGI 6FEAh */
{
    if (flag_isset(F_SCRIPT_BLOCKED) || !recording)
        return;
    if (!script_alloc || G.script_count >= G.script_size || G.script_count >= 256) {
        agi_fail("the script is full (error 11): script.size is %d", G.script_size);
        return;
    }
    script_buf[G.script_count * 2] = (uint8_t)type;
    script_buf[G.script_count * 2 + 1] = (uint8_t)n;
    G.script_count++;
}

void script_reset(void)                                     /* AGI 6FB5h */
{
    if (G.script_size > 0 && !script_alloc)
        script_alloc = 1;           /* (fresh memory is zero, as under agisim) */
    G.script_count = 0;
}

void script_set_size(int n)                                 /* AGI 70A3h */
{
    G.script_size = n;
    script_reset();
}

void script_recording(int on) { recording = on; }
void script_push(void) { G.script_pushed = G.script_count; }
void script_pop(void) { G.script_count = G.script_pushed; }
int script_count(void) { return G.script_count; }
const uint8_t *script_entry(int i) { return script_buf + 2 * i; }

/* ---- the logic table (AGI 1364h, 13A5h) ---- */

static int logic_table_build(void)                          /* AGI 1364h */
{
    int order[256], n = 0;
    for (int i = 0; i < 256; i++)
        if (G.logic[i].data) order[n++] = i;
    for (int a = 1; a < n; a++)             /* in the order they were loaded */
        for (int b = a; b > 0 && G.logic[order[b]].order < G.logic[order[b - 1]].order; b--) {
            int t = order[b]; order[b] = order[b - 1]; order[b - 1] = t;
        }
    if (n > 254) n = 254;
    /* The walk starts at the list's head pointer (DS:096F) as if it were an
     * entry, so the table begins with DS:0971 and [0975h]-[0973h]: 0, 0. */
    put16(logic_tab, G.ds[0x0971]);
    put16(logic_tab + 2, ds16(0x0975) - ds16(0x0973));
    for (int k = 0; k < n; k++) {
        const agi_logic *l = &G.logic[order[k]];
        put16(logic_tab + (k + 1) * 4, order[k]);
        put16(logic_tab + (k + 1) * 4 + 2, (int)(l->scan - l->code));
    }
    put16(logic_tab + (n + 1) * 4, 0xFFFF);
    return (n + 2) * 4;
}

/* Remake addition (Alt+G): note where each loaded logic is running now,
 * so that game_reload puts every logic back where it was. */
void save_logic_snapshot(void) { logic_table_build(); }

void save_logic_scan(int n)                                 /* AGI 13A5h */
{
    agi_logic *l = &G.logic[n & 255];
    if (!l->data) return;
    for (int k = 0; k * 4 + 3 < (int)sizeof logic_tab; k++) {
        int ln = get16(logic_tab + k * 4);
        if (ln == 0xFFFF) return;
        if (ln == n) {
            l->scan = l->code + get16(logic_tab + k * 4 + 2);
            return;
        }
    }
}

void game_id_set(const char *id)                            /* AGI 0E7Eh */
{
    int i;
    for (i = 0; i < 6 && id[i]; i++) ds_img[2 + i] = (uint8_t)id[i];
    ds_img[2 + i] = 0;
}

static const char *game_id(void) { return (const char *)ds_img + 2; }

/* ---- block 1: DS:0002..05E2 ---- */

static void block1_pack(uint8_t *ds)
{
    memcpy(ds, ds_img, DS_SIZE);
    memcpy(ds + 0x0009, G.var, 256);
    memset(ds + 0x0109, 0, 32);
    for (int i = 0; i < 256; i++)
        if (G.flag[i]) ds[0x0109 + i / 8] |= (uint8_t)(0x80 >> (i & 7));
    put16(ds + 0x0129, (int)(G.ticks & 0xFFFF));
    put16(ds + 0x012B, (int)(G.ticks >> 16));
    put16(ds + 0x012D, G.horizon);
    for (int i = 0; i < 4; i++) put16(ds + 0x0131 + 2 * i, G.block[i]);
    put16(ds + 0x0139, G.player_control);
    put16(ds + 0x013B, G.picture);
    put16(ds + 0x013D, G.block_on);
    put16(ds + 0x0141, G.script_size);
    put16(ds + 0x0143, G.script_count);
    for (int i = 0; i < 39; i++) {
        put16(ds + 0x0145 + 4 * i, G.key_map[i][0]);
        put16(ds + 0x0147 + 4 * i, G.key_map[i][1]);
    }
    for (int i = 0; i < 24; i++) {
        size_t n = strlen(G.strings[i]);
        memcpy(ds + 0x020D + 40 * i, G.strings[i], n < 40 ? n + 1 : 40);
    }
    text_save_state(ds);
    put16(ds + 0x05E1, G.script_pushed);
}

static void block1_unpack(const uint8_t *ds)
{
    memcpy(ds_img, ds, DS_SIZE);
    memcpy(G.var, ds + 0x0009, 256);
    for (int i = 0; i < 256; i++)
        G.flag[i] = (ds[0x0109 + i / 8] & (0x80 >> (i & 7))) != 0;
    G.ticks = (uint32_t)get16(ds + 0x0129) | ((uint32_t)get16(ds + 0x012B) << 16);
    G.horizon = (int16_t)get16(ds + 0x012D);
    for (int i = 0; i < 4; i++) G.block[i] = (int16_t)get16(ds + 0x0131 + 2 * i);
    G.player_control = get16(ds + 0x0139);
    G.picture = get16(ds + 0x013B);
    G.block_on = get16(ds + 0x013D);
    G.script_size = get16(ds + 0x0141);
    G.script_count = get16(ds + 0x0143);
    for (int i = 0; i < 39; i++) {
        G.key_map[i][0] = (uint16_t)get16(ds + 0x0145 + 4 * i);
        G.key_map[i][1] = (uint16_t)get16(ds + 0x0147 + 4 * i);
    }
    for (int i = 0; i < 24; i++) {
        memcpy(G.strings[i], ds + 0x020D + 40 * i, 40);
        G.strings[i][39] = 0;
    }
    text_load_state(ds);
    G.script_pushed = get16(ds + 0x05E1);
}

/* ---- the file ---- */

static uint8_t *object_data(size_t *len)                    /* [969], length [96D] */
{
    *len = G.object_file_len > 3 ? G.object_file_len - 3 : 0;
    for (int i = 0; i < G.nitems; i++)
        G.object_file[3 + i * 3 + 2] = G.item_room[i];
    return G.object_file + 3;
}

static int put_block(FILE *f, const void *p, size_t n)      /* AGI 28C6h */
{
    uint8_t len[2] = { (uint8_t)n, (uint8_t)(n >> 8) };
    return fwrite(len, 1, 2, f) == 2 && fwrite(p, 1, n, f) == n;
}

static int get_block(FILE *f, void *p, size_t max)          /* AGI 26B0h */
{
    uint8_t len[2];
    if (fread(len, 1, 2, f) != 2) return 0;
    size_t n = (size_t)(len[0] | (len[1] << 8));
    if (n > max) return 0;          /* (the original would read past the end) */
    return fread(p, 1, n, f) == n;
}

static int write_save(FILE *f)
{
    static uint8_t ds[DS_SIZE], objs[AGI_MAX_OBJS * 0x2B];
    uint8_t d31[31];
    size_t olen;
    memset(d31, 0, sizeof d31);
    memcpy(d31, desc, strlen(desc) < 31 ? strlen(desc) : 31);
    block1_pack(ds);
    for (int i = 0; i < G.nobjs; i++) obj_pack(&G.obj[i], objs + i * 0x2B);
    uint8_t *od = object_data(&olen);
    int tl = logic_table_build();
    return fwrite(d31, 1, 31, f) == 31 &&
           put_block(f, ds + 2, 0x05E1) &&
           put_block(f, objs, (size_t)G.nobjs * 0x2B) &&
           put_block(f, od, olen) &&
           put_block(f, script_buf, (size_t)G.script_size * 2 > sizeof script_buf ? sizeof script_buf : (size_t)G.script_size * 2) &&
           put_block(f, logic_tab, (size_t)tl);
}

static int read_save(FILE *f)
{
    static uint8_t ds[DS_SIZE], objs[AGI_MAX_OBJS * 0x2B];
    size_t olen;
    uint8_t *od = object_data(&olen);
    memset(objs, 0, sizeof objs);
    memcpy(ds, ds_img, DS_SIZE);
    if (fseek(f, 31, SEEK_SET) != 0 ||
        !get_block(f, ds + 2, 0x05E1) ||
        !get_block(f, objs, (size_t)G.nobjs * 0x2B) ||
        !get_block(f, od, olen) ||
        !get_block(f, script_buf, sizeof script_buf) ||
        !get_block(f, logic_tab, sizeof logic_tab))
        return 0;
    block1_unpack(ds);
    for (int i = 0; i < G.nobjs; i++) obj_unpack(&G.obj[i], objs + i * 0x2B);
    for (int i = 0; i < G.nitems; i++) G.item_room[i] = od[i * 3 + 2];
    return 1;
}

/* ---- DOS names ---- */

static int lower(int c) { return (c >= 'A' && c <= 'Z') ? c + 32 : c; }

/* The host file for a DOS path on the pretend drive C:. */
static void host_path(const char *dos, char *out, size_t n)
{
    char rel[200];
    size_t k = 0;
    while (*dos == ' ') dos++;
    if (dos[0] && dos[1] == ':') dos += 2;
    if (*dos != '\\' && *dos != '/') {
        for (const char *c = cwd; *c && k + 1 < sizeof rel; c++) rel[k++] = (char)lower(*c);
        if (*dos && k + 1 < sizeof rel) rel[k++] = '/';
    }
    for (; *dos && k + 1 < sizeof rel; dos++)
        rel[k++] = (char)(*dos == '\\' ? '/' : lower(*dos));
    rel[k] = 0;
    snprintf(out, n, "%s/%s", root, rel[0] == '/' ? rel + 1 : rel);
}

static int is_slash(int c) { return c == '\\' || c == '/'; }

static void cur_dir(char *out)                              /* AGI 5CEAh */
{
    snprintf(out, 32, "\\%s", cwd);
    if (strchr(out, '/')) out[0] = '/';
}

static int dir_exists(char *dir)                            /* AGI 5B15h */
{
    char *s = dir, path[1300];
    struct stat st;
    while (*s == ' ') s++;
    size_t n = strlen(s);
    if (n == 0) { cur_dir(s); n = strlen(s); }
    if (is_slash(s[n - 1]) && n != 1) s[--n] = 0;
    int drive = s[1] == ':' ? lower(s[0]) : 'c';
    if (n == 1 && is_slash(s[0])) return 1;
    if (drive != 'c') return 0;     /* the pretend machine has only C: */
    if (s[1] == ':' && n == 2) return 1;
    host_path(s, path, sizeof path);
    return stat(path, &st) == 0;    /* (find first with attribute 10h) */
}

static void make_name(char *out, int slot)                  /* AGI 5AABh */
{
    size_t n = strlen(dir_dos);
    int last = n ? dir_dos[n - 1] : 0;
    const char *sep = (!last || is_slash(last)) ? "" : strchr(dir_dos, '/') ? "/" : "\\";
    char id[8];
    memcpy(id, ds_img + 2, 7);
    id[7] = 0;
    snprintf(out, 64, "%s%s%ssg.%d", dir_dos, sep, id, slot);
    for (char *c = out; *c; c++) *c = (char)lower(*c);      /* AGI 4FC7h */
}

/* ---- the screens ---- */

/* AGI 86CDh: a box with the message and, on its last row, a black field
 * where the player edits text (max 30 characters). 1 = Enter. */
static int edit_box(const char *msg, char *text)
{
    text_window_open(msg, 31, 0, 1);
    int row = text_window.row + text_window.lines - 1;      /* DS:0D23 */
    int col = text_window.col;                              /* DS:0D21 */
    text_clear_rect(row, col, row, col + 31 - 1, 0);
    text_push_attr();
    text_set_attr(15, 0);
    int k = text_edit(text, 31, row, col);
    text_pop_attr();
    text_close_window();
    return k == 0x0D;
}

static int dir_prompt(int what)                             /* AGI 863Eh */
{
    char buf[300];
    if (!dir_dos[0]) cur_dir(dir_dos);
    for (;;) {
        snprintf(buf, sizeof buf, ds_str(what == 's' ? 0x1978 : 0x19D6), ds_str(0x132F));
        if (!edit_box(buf, dir_dos)) return 0;
        if (dir_exists(dir_dos)) return 1;
        snprintf(buf, sizeof buf, ds_str(0x1C12), dir_dos);
        if (!text_print(buf, -1, -1, -1)) return 0;
    }
}

typedef struct { int slot; char desc[32]; } slot_rec;

/* AGI 8AD8h: is slot n a save of this game? Its description and time. */
static int slot_read(int n, slot_rec *r, double *when)
{
    char name[64], path[1300], id[8];
    struct stat st;
    r->slot = n;
    make_name(name, n);
    host_path(name, path, sizeof path);
    FILE *f = fopen(path, "rb");
    if (!f) { r->desc[0] = 0; return 0; }
    *when = stat(path, &st) == 0 ? (double)st.st_mtime : 0;
    memset(r->desc, 0, sizeof r->desc);
    memset(id, 0, sizeof id);
    int ok = fread(r->desc, 1, 31, f) == 31 && fseek(f, 2, SEEK_CUR) == 0 && fread(id, 1, 7, f) == 7;
    fclose(f);
    if (!ok || strcmp(id, game_id()) != 0) { r->desc[0] = 0; return 0; }
    return 1;
}

static int pick_slot(int what)                              /* AGI 874Dh */
{
    slot_rec r[12];
    int n = 0, sel = 0;
    double best = 0, t;
    char buf[300];
    if (what == 's') {
        for (int i = 0; i < 12; i++)
            if (slot_read(i + 1, &r[i], &t) && t > best) { best = t; sel = i; }
        n = 12;
    } else {
        for (int i = 0; i < 12; i++)
            if (slot_read(i + 1, &r[n], &t)) {
                if (t > best) { best = t; sel = n; }
                n++;
            }
    }
    if (n == 0) {
        snprintf(buf, sizeof buf, ds_str(0x1BD2), dir_dos);
        text_print(buf, -1, -1, -1);
        return 0;
    }
    text_window_open(ds_str(what == 's' ? 0x1A9E : 0x1B22), 34, n + 5, 1);
    int top = text_window.row + 5, col = text_window.col;
    for (int i = 0; i < n; i++) {
        snprintf(buf, sizeof buf, ds_str(0x1874), r[i].desc);              /* " - %s" */
        text_print_at(top + i, col, buf);
    }
    for (;;) {
        text_put_char(top + sel, col, 0x1A);                                /* AGI 8B87h */
        agi_event *e = text_wait_event();
        if (!e) { text_close_window(); return 0; }
        if (e->type == EV_KEY && e->value == 0x0D) {
            snprintf(desc, sizeof desc, "%s", r[sel].desc);
            text_close_window();
            return r[sel].slot;
        }
        if (e->type == EV_KEY && e->value == 0x1B) { text_close_window(); return 0; }
        if (e->type == EV_DIR && (e->value == 1 || e->value == 5)) {
            text_put_char(top + sel, col, ' ');                           /* AGI 8BA7h */
            if (e->value == 1) sel = sel == 0 ? n - 1 : sel - 1;
            else sel = sel == n - 1 ? 0 : sel + 1;
        }
    }
}

static int dialog(int what)                                 /* AGI 851Eh */
{
    int slot = 0;
    text_push_attr();
    sound_stop();
    text_set_attr(0, 15);
    if (dir_prompt(what)) {
        /* (AGI 85DCh asks for the save disk when the directory is on a
         * floppy drive: this machine has only C:) */
        slot = pick_slot(what);
        if (slot && what == 's' && !edit_box(ds_str(0x1BA0), desc))
            slot = 0;
        if (slot) make_name(file_dos, slot);
    }
    text_pop_attr();
    return slot;
}

/* AGI 2753h-2789h / 2512h-254Fh: "About to save/restore..." Enter or Esc. */
static int confirm(int fmt)
{
    char buf[400];
    snprintf(buf, sizeof buf, ds_str(fmt), desc, file_dos, ds_str(0x0C31));
    text_window_open(buf, 35, 0, 0);
    return key_wait_enter_esc() == 1;
}

void save_game(void)                                        /* AGI 2753h */
{
    char buf[300], path[1300];
    char esc = text_escape;
    G.clock_paused = 1;
    text_escape = '@';
    if (dialog('s') && confirm(0x0DAE)) {
        host_path(file_dos, path, sizeof path);
        FILE *f = fopen(path, "wb");
        if (!f) {
            snprintf(buf, sizeof buf, ds_str(0x0DE8), dir_dos);
            text_print(buf, -1, -1, -1);
        } else {
            int ok = write_save(f);
            if (fclose(f) != 0) ok = 0;
            if (!ok) {
                remove(path);
                text_print(ds_str(0x0E3E), -1, -1, -1);
            }
        }
    }
    text_close_window();
    text_escape = esc;
    G.clock_paused = 0;
}

int restore_game(void)                                      /* AGI 2512h */
{
    char buf[300], path[1300];
    char esc = text_escape;
    int done = 0;
    G.clock_paused = 1;
    text_escape = '@';
    if (dialog('r') && confirm(0x0D2C)) {
        host_path(file_dos, path, sizeof path);
        FILE *f = fopen(path, "rb");
        if (!f) {
            snprintf(buf, sizeof buf, ds_str(0x0D6B), file_dos);
            text_print(buf, -1, -1, -1);
        } else {
            int ok = read_save(f);
            fclose(f);
            if (!ok) {
                text_print(ds_str(0x0D7F), -1, -1, -1);
                G.quit = 1;                                 /* AGI 02AEh */
            } else {
                G.var[V_COMPUTER] = (uint8_t)G.machine;
                G.var[V_MONITOR] = (uint8_t)G.display_type;
                if (G.machine == 0) {
                    G.var[V_SOUND_TYPE] = 1;
                } else {
                    G.var[V_SOUND_TYPE] = 3;
                    flag_set(F_LOGIC0_FIRST);
                }
                game_reload();                              /* AGI 6755h */
                memset(G.controller, 0, sizeof G.controller);   /* AGI 4C23h */
                flag_set(F_RESTORED);
                menu_enable_all();                          /* AGI 9247h */
                done = 1;
            }
        }
    }
    text_close_window();
    text_escape = esc;
    G.clock_paused = 0;
    return done;
}
