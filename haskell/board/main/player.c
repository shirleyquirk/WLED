#include "player.h"
#include "sums.h"
#include <stdlib.h>
#include <string.h>

/* How long each instruction is. */
static inline int length(int op) { return op == 15 ? 12 : op == 12 || op == 13 ? 8 : 4; }

static bool checked(const uint8_t *c, int len, int from, int scalars, int vectors, int phases, int tables, const show_t *s, bool canvas, bool perLight) {
    bool ready[256] = {0};
    for (int i = 0; i < from; i++) ready[i] = true;
    if (perLight) ready[224] = ready[225] = ready[226] = true;
    for (int i = 0; i < len;) {
        int op = c[i], size = length(op);
        if (op > 15 || i + size > len) return false;
        int dst = c[i + 1], a = c[i + 2], b = c[i + 3];
        if (perLight ? dst < 227 || dst >= 224 + vectors : dst < from || dst >= scalars) return false;
        if (!ready[a]) return false;
        if (op == 0 && (perLight || b >= phases)) return false;
        if (op >= 1 && op <= 7 && !ready[b]) return false;
        if ((op >= 13 && op <= 15) && !ready[b]) return false;
        if (op == 13 && (!perLight || c[i + 4] >= s->passes - 1 || (canvas && s->pass[c[i + 4]].lights) || c[i + 5] > 3)) return false;
        if (op == 15) {
            if (!perLight || c[i + 4] >= s->passes - 1 || !s->pass[c[i + 4]].across || c[i + 5] > 3) return false;
            for (int k = 6; k < 9; k++) if (c[i + k] >= 224 || !ready[c[i + k]]) return false;
        }
        if (op == 12) {
            if (b >= tables) return false;
            for (int k = 4; k < 8; k++) if (c[i + k] >= 224 || !ready[c[i + k]]) return false;
        }
        ready[dst] = true;
        i += size;
    }
    return true;
}

static bool passLoad(pass_t *p, const uint8_t *b, size_t size, const show_t *s) {
    if (size < 16 || b[0] != 76 || ((uintptr_t)b & 3)) return false;
    int scalars = b[1], vectors = b[2], knobs = b[3], phases = b[4], tables = b[5], consts = b[6];
    p->frameLen = b[8] | b[9] << 8; p->lightLen = b[10] | b[11] << 8;
    if (scalars > SCALARS || vectors < 3 || vectors > SLOTS || phases > PHASES || tables > TABLES) return false;
    if (!(p->scalar = calloc(scalars, sizeof(float)))) return false;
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
    p->frame = b + at; p->light = p->frame + p->frameLen; p->out = p->light + p->lightLen;
    if (at + p->frameLen + p->lightLen + (p->diffused ? 8 : 4) > size) return false;
    if (!checked(p->frame, p->frameLen, from, scalars, vectors, phases, tables, s, p->across, false)) return false;
    if (!checked(p->light, p->lightLen, scalars, scalars, vectors, phases, tables, s, p->across, true)) return false;
    for (int i = 0; i < (p->across || p->lights ? 4 : 3); i++) if (p->out[i] >= 224 ? p->out[i] >= 224 + vectors : p->out[i] >= scalars) return false;
    return !p->diffused || p->out[4] < scalars;
}

bool showLoad(show_t *s, const uint8_t *b, size_t size, int lights) {
    memset(s, 0, sizeof *s);
    if (size < 4 || b[0] != 83 || b[1] < 1 || b[1] > PASSES || ((uintptr_t)b & 3)) return false;
    const int passes = s->passes = b[1];
    s->lights = lights;
    size_t at = 4;
    for (int k = 0; k < passes; k++) {                      /* what each one is, as others may look at it */
        if (at + 4 > size) return false;
        pass_t *p = &s->pass[k];
        p->across = b[at + 2]; p->lights = b[at + 3] == 1; p->diffused = b[at + 3] == 2;
        if (b[at + 3] > 2 || (p->diffused && !p->across) || p->across > ACROSS || (p->lights && p->across)) return false;
        if ((!p->across && !p->lights) != (k == passes - 1)) return false;
        at += 4 + (b[at] | b[at + 1] << 8);
    }
    at = 4;
    for (int k = 0; k < passes; k++) {
        pass_t *p = &s->pass[k];
        const size_t len = b[at] | b[at + 1] << 8;
        at += 4;
        if (at + len > size || !passLoad(p, b + at, len, s)) return false;
        if (p->across) {
            const size_t cells = (size_t)p->across * p->across;
            p->front = calloc(cells, sizeof(cell_t)); p->back = calloc(cells, sizeof(cell_t));
            if (!p->front || !p->back) return false;
        }
        if (p->lights && !(p->front = calloc(lights, sizeof(cell_t)))) return false;
        at += len;
    }
    return true;
}

void showFree(show_t *s) {
    for (int k = 0; k < s->passes; k++) { free(s->pass[k].front); free(s->pass[k].back); free(s->pass[k].scalar); }
    memset(s, 0, sizeof *s);
}

/* Between four cells, a mix of them. Off the edge, nothing. */
static inline float look(const cell_t *c, int across, int part, float u, float v) {
    u = (u + 1) * 0.5f * across + 0.5f; v = (v + 1) * 0.5f * across + 0.5f;    /* one more than the cell, so it's positive */
    if (!(u > 0 && v > 0 && u < across + 1 && v < across + 1)) return 0;
    const int i = (int)u, j = (int)v;
    const float fu = u - i, fv = v - j;
    const cell_t *p = c + (j - 1) * across + (i - 1);
    if (i > 0 && j > 0 && i < across && j < across) {
        const float a = p[0][part] + (p[1][part] - p[0][part]) * fu;
        const float b = p[across][part] + (p[across + 1][part] - p[across][part]) * fu;
        return (a + (b - a) * fv) * (1.0f / 65535.0f);
    }
    float sum = 0;
    if (j > 0) sum += (1 - fv) * ((i > 0 ? (1 - fu) * p[0][part] : 0) + (i < across ? fu * p[1][part] : 0));
    if (j < across) sum += fv * ((i > 0 ? (1 - fu) * p[across][part] : 0) + (i < across ? fu * p[across + 1][part] : 0));
    return sum * (1.0f / 65535.0f);
}

static inline float unit(float v) { return higher(lower(v, 1.0f), 0.0f); }

/* Square root, within 0.2%: the chip has no quick one. */
static inline float nearRoot(float a) {
    union { float f; int32_t i; } y = {a = higher(a, 1e-6f)};
    y.i = 0x5f3759df - (y.i >> 1);
    return a * y.f * (1.5f - 0.5f * a * y.f * y.f);
}

/* The soft round spots over a place: red, green, blue, cover. See spotted in Reference.hs. */
static void spots(const cell_t *c, int across, float u, float v, float size, float soft, float swell, float *out, int stride) {
    float sum[3] = {0}, total = 0;
    size = higher(lower(size, 2.5f), 0.1f); soft = unit(soft); swell = unit(swell);
    const float x = (u + 1) * 0.5f * across - 0.5f, y = (v + 1) * 0.5f * across - 0.5f;
    if (x > -3 && y > -3 && x < across + 3 && y < across + 3) {
        const float steep = 1.0f / (1.02f - higher(1 - soft, 0.02f)), all = steep / size;
        const int i0 = (int)higher(whole(x - size) + 1, 0), i1 = (int)lower(whole(x + size), across - 1);
        const int j0 = (int)higher(whole(y - size) + 1, 0), j1 = (int)lower(whole(y + size), across - 1);
        for (int j = j0; j <= j1; j++) for (int i = i0; i <= i1; i++) {
            const float dx = i - x, dy = j - y, far = dx * dx + dy * dy;
            if (far >= size * size) continue;
            const uint16_t *p = c[j * across + i];
            const uint16_t top = p[0] > p[1] ? (p[0] > p[2] ? p[0] : p[2]) : (p[1] > p[2] ? p[1] : p[2]);
            const float cover = p[3] * (1.0f / 65535.0f);
            const float mine = swell > 0 ? size * (1 + swell * (nearRoot(top * cover * (1.0f / 65535.0f)) - 1)) : size;
            if (far >= mine * mine) continue;
            const float w = cover * lower(1, (mine - nearRoot(far)) * (swell > 0 ? steep / mine : all));
            sum[0] += w * p[0]; sum[1] += w * p[1]; sum[2] += w * p[2]; total += w;
        }
    }
    const float share = total > 0 ? 1.0f / (total * 65535.0f) : 0;
    for (int k = 0; k < 3; k++) out[k * stride] = sum[k] * share;
    out[3 * stride] = lower(total, 1);
}

/* Fewer shades, even to the eye. What a cell can't show goes to the next one and the three below (Floyd and Steinberg). */
static void diffuse(cell_t *c, int across, float shades) {
    const float steps = higher(1, lower(255, shades - 1)), size = 1 / steps;
    static float owed[2][ACROSS + 2][3];
    memset(owed, 0, sizeof owed);
    for (int j = 0; j < across; j++) {
        float (*here)[3] = owed[j & 1], (*next)[3] = owed[~j & 1];
        memset(next, 0, sizeof owed[0]);
        for (int i = 0; i < across; i++, c++) for (int k = 0; k < 3; k++) {
            const float want = nearRoot((*c)[k] * (1.0f / 65535.0f)) + here[i + 1][k];
            const float got = unit(whole(want * steps + 0.5f) * size), off = (want - got) * (1 / 16.0f);
            here[i + 2][k] += 7 * off; next[i][k] += 3 * off; next[i + 1][k] += 5 * off; next[i + 2][k] += off;
            (*c)[k] = (uint16_t)(got * got * 65535.0f + 0.5f);
        }
    }
}

/* All four parts at once, on the first that's asked for. The others find them kept. Apart from run, to keep that quick. */
static __attribute__((noinline)) void spotsBatch(const show_t *s, const pass_t *p, const uint8_t *c, const float *a, const float *b, int as, int bs, int n, float *d) {
    static float kept[4][BATCH]; static uint8_t which[6]; static int count;
    const uint8_t now[6] = {c[2], c[3], c[4], c[6], c[7], c[8]};
    if (c[9] || count != n || memcmp(which, now, sizeof now)) {
        const pass_t *from = &s->pass[c[4]];
        for (int i = 0; i < n; i++, a += as, b += bs) spots(from->front, from->across, *a, *b, p->scalar[c[6]], p->scalar[c[7]], p->scalar[c[8]], &kept[0][i], BATCH);
        memcpy(which, now, sizeof now); count = n;
    }
    memcpy(d, kept[c[5]], n * sizeof(float));
}

static void run(show_t *s, pass_t *p, const uint8_t *c, int len, const float *const place[3], int n, int at, float dt) {
#define AT(r) ((r) < 224 ? &p->scalar[r] : (r) < 227 ? place[(r) - 224] : s->slot[(r) - 227])
#define EACH(sum) for (int i = n; i; i--, a += as, b += bs) *d++ = (sum); break
    for (const uint8_t *end = c + len; c < end; c += 4) {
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
        case 14: EACH(noise(*a, *b));
        case 13: {
            const pass_t *from = &s->pass[c[4]];
            const cell_t *cells = from->front;
            if (from->lights) { for (int i = 0; i < n; i++) d[i] = cells[at + i][c[5]] * (1.0f / 65535.0f); c += 4; break; }
            for (int i = n; i; i--, a += as, b += bs) *d++ = look(cells, from->across, c[5], *a, *b);
            c += 4;
            break;
        }
        case 15: spotsBatch(s, p, c, a, b, as, bs, n, d); c += 8; break;
        case 12: {
            const table_t *t = &p->tables[c[3]];
            const float at = p->scalar[c[4]], dc = p->scalar[c[5]], su = p->scalar[c[6]], re = p->scalar[c[7]];
            for (int i = n; i; i--, a += as) *d++ = play(t->notes, t->count, t->period, *a, at, dc, su, re);
            c += 4;
        }
        }
    }
}

void showTick(show_t *s, float now, float dt, const float *x, const float *y, const float *height, int n, uint8_t *rgb) {
    if (n > s->lights) n = s->lights;
    for (int k = 0; k < s->passes; k++) {
        pass_t *p = &s->pass[k];
        const int across = p->across, total = across ? across * across : n;
        const bool keeps = across || p->lights;
        cell_t *to = p->lights ? p->front : p->back;        /* a light only looks at its own */
        const float *place[3] = {x, y, height};
        float u[BATCH], v[BATCH];
        static const float zero[BATCH];
        p->scalar[p->now] = now;
        run(s, p, p->frame, p->frameLen, place, 1, 0, dt);
        for (int at = 0, m; at < total; at += m) {
            m = total - at < BATCH ? total - at : BATCH;
            if (across) {
                for (int i = 0; i < m; i++) {
                    u[i] = (float)(2 * ((at + i) % across) + 1) / across - 1;
                    v[i] = (float)(2 * ((at + i) / across) + 1) / across - 1;
                }
                place[0] = u; place[1] = v; place[2] = zero;
            }
            run(s, p, p->light, p->lightLen, place, m, at, dt);
            for (int part = 0; part < (keeps ? 4 : 3); part++) {
                const int r = p->out[part], step = r >= 224;
                const float *f = AT(r);
                if (keeps) for (int i = 0; i < m; i++, f += step) to[at + i][part] = (uint16_t)(unit(*f) * 65535.0f + 0.5f);
                else for (int i = 0; i < m; i++, f += step) rgb[3 * (at + i) + part] = (uint8_t)(unit(*f) * 255.0f + 0.5f);
            }
            if (!across) for (int i = 0; i < 3; i++) place[i] += m;
        }
        if (p->diffused) diffuse(p->back, across, p->scalar[p->out[4]]);
        if (across) { cell_t *t = p->front; p->front = p->back; p->back = t; }
    }
}
