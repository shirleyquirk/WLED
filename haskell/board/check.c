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
    int worst = 0, lit = 0;
    if (!showLoad(&s, b, n)) { printf("%s refused\n", name); bad = 1; return; }
    for (int t = 0; t < TICKS; t++) {
        uint8_t o[3 * N];
        showTick(&s, 7.52f + 0.04f * t, 0.04f, X, Y, H, N, o);
        for (int i = 0; i < 3 * N; i++) {
            double e;
            if (fscanf(f, "%lf", &e) != 1) exit(2);
            int d = abs(o[i] - (int)(e * 255 + .5));
            lit += e * 255 > 1;
            if (d > worst) worst = d;
        }
    }
    showFree(&s);
    printf("%-8s worst difference of 255: %d  (%d of %d values lit)\n", name, worst, lit, 3 * N * TICKS);
    if (worst > 3 || !lit) bad = 1;
}
int main(void) {
    f = fopen("expected.txt", "r");
    for (int i = 0; i < N; i++) { double h = i / 39.0, a = 2.4 * i, r = 0.9 - 0.7 * h; X[i] = cos(a) * r; Y[i] = sin(a) * r; H[i] = h; }
#define ONE(n) one(#n, n##_b, sizeof n##_b);
    EVERY(ONE)
    int took = 0; static uint8_t m[sizeof tree_b] __attribute__((aligned(4))); uint8_t o[3 * N];
    srand(1);
    for (int k = 0; k < 40000; k++) {                /* damaged shows must be refused, or run harmlessly */
        memcpy(m, tree_b, sizeof m);
        for (int j = 0; j < 1 + k % 3; j++) m[rand() % sizeof m] = rand();
        if (showLoad(&s, m, sizeof m)) { took++; if (k % 20 == 0) showTick(&s, 1, 0.04f, X, Y, H, N, o); }
        showFree(&s);
    }
    printf("damaged shows: %d of 40000 accepted, none misbehaved\n", took);
    return bad;
}
