#include <stdio.h>
#include "esp_timer.h"
#include "esp_heap_caps.h"
int mhs_main(int, char **);
static int64_t last, first; static int n, sum;
void report(int v) { int64_t t = esp_timer_get_time(); if (!n) first = t; n++; sum += v;
  if (n % 10 == 1) printf("BENCH light %d = %d after %lld thousand instructions; free heap %u\n", n, v, (t - last) / 4, (unsigned)heap_caps_get_free_size(MALLOC_CAP_8BIT));
  last = t; if (n == 40) printf("BENCH mean %lld thousand instructions a light, sum %d\nBENCH done\n", (t - first) / 39 / 4, sum); }
void app_main(void) { printf("BENCH free heap %u, biggest piece %u\n", (unsigned)heap_caps_get_free_size(MALLOC_CAP_8BIT), (unsigned)heap_caps_get_largest_free_block(MALLOC_CAP_8BIT)); last = esp_timer_get_time(); { static char *v[] = {"lights", 0}; mhs_main(1, v); } printf("BENCH ended\nBENCH done\n"); }
void main_setup(void) {}
