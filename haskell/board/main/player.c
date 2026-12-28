#include "player.h"
#include "sums.h"
#include <string.h>

static bool checked(const uint8_t *c, int len, int from, int scalars, int vectors, int phases, int tables, bool perLight) {
    bool ready[256] = {0};
    for (int i = 0; i < from; i++) ready[i] = true;
    if (perLight) ready[224] = ready[225] = ready[226] = true;
    for (int i = 0; i < len;) {
        int op = c[i], size = op == 12 ? 8 : 4;
        if (op > 12 || i + size > len) return false;
        int dst = c[i + 1], a = c[i + 2], b = c[i + 3];
        if (perLight ? dst < 227 || dst >= 224 + vectors : dst < from || dst >= scalars) return false;
        if (!ready[a]) return false;
        if (op == 0 && (perLight || b >= phases)) return false;
        if (op >= 1 && op <= 7 && !ready[b]) return false;
        if (op == 12) {
            if (b >= tables) return false;
            for (int k = 4; k < 8; k++) if (c[i + k] >= 224 || !ready[c[i + k]]) return false;
        }
        ready[dst] = true;
        i += size;
    }
    return true;
}

bool playerLoad(player_t *p, const uint8_t *b, size_t size) {
    memset(p, 0, sizeof *p);
    if (size < 16 || b[0] != 76 || ((uintptr_t)b & 3)) return false;
    int scalars = b[1], vectors = b[2], knobs = b[3], phases = b[4], tables = b[5], consts = b[6];
    p->frameLen = b[8] | b[9] << 8; p->lightLen = b[10] | b[11] << 8;
    if (scalars > SCALARS || vectors < 3 || vectors > SLOTS || phases > PHASES || tables > TABLES) return false;
    int from = consts + 1 + knobs;
    if (from > scalars) return false;
    size_t at = 12, need = at + 4 * consts + 12 * knobs;
    if (need > size) return false;
    memcpy(p->scalar, b + at, 4 * consts); at += 4 * consts;
    p->now = consts;
    for (int k = 0; k < knobs; k++, at += 12) memcpy(&p->scalar[consts + 1 + k], b + at, 4);
    for (int k = 0; k < tables; k++) {
        if (at + 8 > size) return false;
        table_t *t = &p->tables[k];
        memcpy(&t->period, b + at, 4);
        t->count = b[at + 4] | b[at + 5] << 8;
        t->notes = (const float *)(b + at + 8);
        at += 8 + 12 * (size_t)t->count;
        if (at > size || !(t->period >= 1.0f)) return false;
    }
    p->vectors = vectors;
    p->frame = b + at; p->light = p->frame + p->frameLen; p->out = p->light + p->lightLen;
    if (at + p->frameLen + p->lightLen + 4 > size) return false;
    if (!checked(p->frame, p->frameLen, from, scalars, vectors, phases, tables, false)) return false;
    if (!checked(p->light, p->lightLen, scalars, scalars, vectors, phases, tables, true)) return false;
    for (int i = 0; i < 3; i++) if (p->out[i] >= 224 ? p->out[i] >= 224 + vectors : p->out[i] >= scalars) return false;
    return true;
}

static void run(player_t *p, const uint8_t *c, int len, const float *const place[3], int n, float dt) {
#define AT(r) ((r) < 224 ? &p->scalar[r] : (r) < 227 ? place[(r) - 224] : p->slot[(r) - 227])
#define EACH(sum) for (int i = n; i; i--, a += as, b += bs) *d++ = (sum); break
    for (const uint8_t *end = c + len; c < end; c += c[0] == 12 ? 8 : 4) {
        float *d = (float *)AT(c[1]);
        const float *a = AT(c[2]), *b = c[0] == 0 || c[0] == 12 ? a : AT(c[3]);
        const int as = c[2] >= 224, bs = c[3] >= 224;
        switch (c[0]) {
        case 0: *d = p->phase[c[3]] += *a * dt; break;
        case 1: EACH(*a + *b);
        case 2: EACH(*a - *b);
        case 3: EACH(*a * *b);
        case 4: EACH(divide(*a, *b));
        case 5: EACH(lower(*a, *b));
        case 6: EACH(higher(*a, *b));
        case 7: EACH(above(*a, *b));
        case 8: EACH(wave(*a));
        case 9: EACH(root(*a));
        case 10: EACH(fabsf(*a));
        case 11: EACH(whole(*a));
        case 12: {
            const table_t *t = &p->tables[c[3]];
            const float at = p->scalar[c[4]], dc = p->scalar[c[5]], su = p->scalar[c[6]], re = p->scalar[c[7]];
            for (int i = n; i; i--, a += as) *d++ = play(t->notes, t->count, t->period, *a, at, dc, su, re);
        }
        }
    }
}

void playerFrame(player_t *p, float now, float dt, const float *x, const float *y, const float *height, int n, uint8_t *rgb) {
    const float *place[3] = {x, y, height};
    p->scalar[p->now] = now;
    run(p, p->frame, p->frameLen, place, 1, dt);
    for (int m; n > 0; n -= m) {
        m = n < BATCH ? n : BATCH;
        run(p, p->light, p->lightLen, place, m, dt);
        for (int k = 0; k < 3; k++) {
            const int r = p->out[k], step = r >= 224;
            const float *v = AT(r);
            for (int i = 0; i < m; i++, v += step) rgb[3 * i + k] = (uint8_t)(higher(lower(*v, 1.0f), 0.0f) * 255.0f + 0.5f);
        }
        rgb += 3 * m;
        for (int k = 0; k < 3; k++) place[k] += m;
    }
}
