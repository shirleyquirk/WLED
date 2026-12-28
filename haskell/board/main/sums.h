/* The handful of sums an effect is made of, shared by the player and the plain C. */
#pragma once
#include <math.h>
#include <stdint.h>
static inline float whole(float a) {
    if (!(fabsf(a) < 8388608.0f)) return a;     /* too big to have a fraction */
    int i = (int)a; return (float)(i - (a < (float)i));
}
static inline float lower(float a, float b) { return a < b ? a : b; }
static inline float higher(float a, float b) { return a > b ? a : b; }
static inline float above(float a, float b) { return a > b ? 1.0f : 0.0f; }
static inline float divide(float a, float b) { return b == 0.0f ? 0.0f : a / b; }
static inline float root(float a) { return a > 0.0f ? __builtin_sqrtf(a) : 0.0f; }
static inline float wave(float a) {             /* once round for every 1, within 0.0011 of sine */
    a -= whole(a + 0.5f);
    float s = a * (8.0f - 16.0f * fabsf(a));
    return s * (0.775f + 0.225f * fabsf(s));
}
/* The loudest note still ringing. Notes are start, stop, level, in order of start. */
static inline float play(const float *e, int n, float period, float t, float a, float d, float s, float r) {
    float best = 0.0f;
    t -= period * whole(t / period);
    for (; n; n--, e += 3) {
        float x = t - e[0], held = e[1] - e[0], after = t - e[1];
        if (x < 0.0f) break;
        if (after >= r) continue;
        float at = after < 0.0f ? x : held;
        float v = at < a ? at / a : higher(s, 1.0f - (1.0f - s) * (at - a) / d);
        if (after >= 0.0f) v *= 1.0f - after / r;
        best = higher(best, v * e[2]);
    }
    return best;
}
