#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#include "esp_timer.h"
#include "esp_heap_caps.h"
#include "player.h"
#include "sums.h"
#include "programs.h"
enum { N = 812 };
static float X[N], Y[N], H[N], S[8]; static uint8_t o[3 * N]; static player_t p;
static int64_t t0; static float unit;
static void go(void) { t0 = esp_timer_get_time(); }
static float done(void) { return (esp_timer_get_time() - t0) * unit / 1000; }   /* thousand instructions */
#define ONE(n) { float ph[8] = {0}, k[8]; int ok = playerLoad(&p, n##_b, sizeof n##_b); \
  for (int i = 0; i < n##_b[3]; i++) k[i] = p.scalar[n##_b[6] + 1 + i]; float a = 0, b = 0; \
  for (int f = 0; f < 10; f++) { float t = 3 + f * .73f; go(); playerFrame(&p, t, .04f, X, Y, H, N, o); a += done(); \
    go(); n##_c(X, Y, H, N, t, .04f, k, ph, o); b += done(); } \
  go(); for (int f = 0; f < 10; f++) playerLoad(&p, n##_b, sizeof n##_b); \
  printf("BENCH %-8s ok %d  player %.0f  plain C %.0f  load+check %.1f  (thousand instructions a frame)\n", #n, ok, a / 10, b / 10, done() / 10); }
void app_main(void) {
  for (int i = 0; i < N; i++) { float h = i / (float)(N - 1), a = 2.4f * i, r = .9f - .7f * h; X[i] = cosf(a) * r; Y[i] = sinf(a) * r; H[i] = h; }
  unit = 1; go(); int c = 1000000; asm volatile("1: nop\n nop\n addi %0,%0,-1\n bnez %0,1b" : "+r"(c)); unit = 4e6f / (esp_timer_get_time() - t0);
  printf("BENCH %.0f instructions a microsecond; player state %u bytes; free heap %u\n", unit, (unsigned)sizeof p, (unsigned)heap_caps_get_free_size(MALLOC_CAP_8BIT));
  EVERY(ONE)
  printf("BENCH done\n");
}
