/* The board's player against the slow, plain meaning of each show. */
#include "player.h"
#include "shows.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
enum { N = 40, TICKS = 12 };
static FILE *f; static float X[N], Y[N], H[N]; static show_t s; static int bad;
static void one(const char *name, const uint8_t *b, size_t n) {
    int worst = 0, lit = 0, off = 0; double owed[3 * N] = {0}, most = 0;
    if (!showLoad(&s, b, n, N)) { printf("%s refused\n", name); bad = 1; return; }
    for (int t = 0; t < TICKS; t++) {
        uint8_t o[3 * N];
        showTick(&s, 7.52f + 0.04f * t, 0.04f, X, Y, H, N, o);
        for (int i = 0; i < 3 * N; i++) {
            double e;
            if (fscanf(f, "%lf", &e) != 1) exit(2);
            int d = abs(o[i] - (int)(e * 255 + .5));
            lit += e * 255 > 1; off += d > 3; owed[i] += o[i] - e * 255; if (fabs(owed[i]) > most) most = fabs(owed[i]);
            if (d > worst) worst = d;
        }
    }
    showFree(&s);
    printf("%-8s worst difference of 255: %d  (%d of %d values lit, %d off by more than 3, running total never out by more than %.1f)\n", name, worst, lit, 3 * N * TICKS, off, most);
    /* Dithering turns a tiny difference into a whole level a tick early or late. It must not add up: rounding to bytes may owe half a step a tick.
       Halftone's cells can land on the other shade when they're on the line between two: allow 2 values in 100. */
    if ((!strcmp(name, "swell") ? most > 255 / 12.0 + TICKS / 2.0 : !strcmp(name, "halftone") ? off > 3 * N * TICKS / 50 : worst > 3) || !lit) bad = 1;
}
/* Damaged shows must be refused, or run harmlessly. */
static void damage(const uint8_t *from, size_t n) {
    int took = 0; static uint8_t m[8192] __attribute__((aligned(4))); uint8_t o[3 * N];
    if (n > sizeof m) exit(3);
    srand(1);
    for (int k = 0; k < 20000; k++) {
        memcpy(m, from, n);
        for (int j = 0; j < 1 + k % 3; j++) m[rand() % n] = rand();
        if (showLoad(&s, m, n, N)) { took++; if (k % 20 == 0) showTick(&s, 1, 0.04f, X, Y, H, N, o); }
        showFree(&s);
    }
    printf("damaged shows: %d of 20000 accepted, none misbehaved\n", took);
}
int main(void) {
    f = fopen("expected.txt", "r");
    for (int i = 0; i < N; i++) { double h = i / 39.0, a = 2.4 * i, r = 0.9 - 0.7 * h; X[i] = cos(a) * r; Y[i] = sin(a) * r; H[i] = h; }
#define ONE(n) one(#n, n##_b, sizeof n##_b);
    EVERY(ONE)
    damage(halftone_b, sizeof halftone_b); damage(tree_b, sizeof tree_b); damage(swell_b, sizeof swell_b);
    return bad;
}
