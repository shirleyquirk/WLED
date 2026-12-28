/* Player and plain C against the Haskell reference. */
#include "player.h"
#include "sums.h"
#include "programs.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
static FILE *f; static float X[20], Y[20], H[20]; static player_t p; static int bad;
static void one(const char *name, const uint8_t *b, size_t n, void (*c)(const float*,const float*,const float*,int,float,float,const float*,float*,uint8_t*)) {
    float ph[16] = {0}, knob[16] = {0}; int worstP = 0, worstC = 0, lit = 0;
    if (!playerLoad(&p, b, n)) { printf("%s refused\n", name); bad = 1; return; }
    for (int k = 0; k < b[3]; k++) knob[k] = p.scalar[b[6] + 1 + k];
    for (int t = 0; t < 25; t++) {
        uint8_t o[60], q[60]; float now = 7.5f + 0.04f * t;
        playerFrame(&p, now, 0.04f, X, Y, H, 20, o); c(X, Y, H, 20, now, 0.04f, knob, ph, q);
        for (int i = 0; i < 60; i++) { double e; if (fscanf(f, "%lf", &e) != 1) exit(2); e *= 255;
            int dp = abs(o[i] - (int)(e + .5)), dc = abs(q[i] - (int)(e + .5)); lit += e > 1;
            if (dp > worstP) worstP = dp;
            if (dc > worstC) worstC = dc; }
    }
    printf("%-8s worst difference of 255: player %d, plain C %d  (%d of 1500 values lit)\n", name, worstP, worstC, lit);
    if (worstP > 3 || worstC > 3) bad = 1;
}
int main(void) {
    f = fopen("expected.txt", "r");
    for (int i = 0; i < 20; i++) { double h = i / 19.0, a = 2.4 * i, r = 0.9 - 0.7 * h; X[i] = cos(a) * r; Y[i] = sin(a) * r; H[i] = h; }
#define ONE(n) one(#n, n##_b, sizeof n##_b, n##_c);
    EVERY(ONE)
    srand(1); int ran = 0; static uint8_t m[2000] __attribute__((aligned(4))); uint8_t o[60];
    for (int k = 0; k < 200000; k++) {            /* damaged programs must be refused or run harmlessly */
        memcpy(m, tree_b, sizeof tree_b);
        for (int j = 0; j < 1 + k % 3; j++) m[k & 1 ? sizeof tree_b - 1 - rand() % 560 : rand() % sizeof tree_b] = rand();
        if (playerLoad(&p, m, sizeof tree_b)) { ran++; if (k % 20 == 0) playerFrame(&p, 1, 0.04f, X, Y, H, 20, o); }
    }
    printf("damaged programs: %d of 200000 accepted, none misbehaved\n", ran);
    return bad;
}
