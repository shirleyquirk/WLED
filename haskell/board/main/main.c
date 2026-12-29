#include <math.h>
#include <stdio.h>
#include "esp_heap_caps.h"
#include "esp_timer.h"
#include "player.h"
#include "shows.h"
enum { N = 812, TICKS = 6 };
static float X[N], Y[N], H[N];
static uint8_t rgb[3 * N];
static show_t s;
static void one(const char *name, const uint8_t *b, size_t size) {
    const size_t before = heap_caps_get_free_size(MALLOC_CAP_8BIT);
    if (!showLoad(&s, b, size, N)) { printf("BENCH %s refused\n", name); showFree(&s); return; }
    const size_t used = before - heap_caps_get_free_size(MALLOC_CAP_8BIT);
    const int64_t t = esp_timer_get_time();
    for (int k = 0; k < TICKS; k++) showTick(&s, 3 + k * 0.73f, 0.04f, X, Y, H, N, rgb);
    /* The emulator is set to 250 instructions a microsecond. */
    printf("BENCH %-8s %5u bytes, %6u of memory, %5lld thousand instructions a frame\n", name, (unsigned)size, (unsigned)used, (esp_timer_get_time() - t) / 4 / TICKS);
    showFree(&s);
}
void app_main(void) {
    for (int i = 0; i < N; i++) {
        const float h = i / (float)(N - 1), a = 2.4f * i, r = 0.9f - 0.7f * h;
        X[i] = cosf(a) * r; Y[i] = sinf(a) * r; H[i] = h;
    }
#define ONE(n) one(#n, n##_b, sizeof n##_b);
    EVERY(ONE)
    printf("BENCH player %u bytes. BENCH done\n", (unsigned)sizeof s);
}
