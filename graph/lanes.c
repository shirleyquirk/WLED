/* Can the dots be worked out four at a time? One circle on a run of lights, with no branches, so that each lane is another
   light and overlaps stay in order. Prints nanoseconds a light, for runs of different lengths:
     for v in -fno-tree-vectorize -ftree-vectorize; do cc -O3 -ffast-math -msse4.1 $v lanes.c -lm -o lanes && ./lanes; done */
#include <math.h>
#include <stdio.h>
#include <time.h>

enum { N = 1024 };
static float u[N], v[N], left[N], r[N], g[N], b[N];

__attribute__((noinline)) static void lay(int n, float *restrict left, float *restrict r, float *restrict g, float *restrict b,
                                          const float *restrict u, const float *restrict v, const float *c) {
  float fade = 4 / c[2];
  for (int i = 0; i < n; i++) {
    float du = u[i] - c[0], dv = v[i] - c[1];
    float k = (c[2] - sqrtf(du * du + dv * dv)) * fade;
    k = k < 0 ? 0 : k > 1 ? 1 : k;
    float add = left[i] * k;
    r[i] += add * c[3];
    g[i] += add * c[4];
    b[i] += add * c[5];
    left[i] -= add;
  }
}

int main(void) {
  for (int i = 0; i < N; i++) { u[i] = i % 32 * 0.1f; v[i] = i / 32 * 0.1f; left[i] = 1; }
  int runs[] = {4, 8, 16, 64, 812};
  for (int k = 0; k < 5; k++) {
    int n = runs[k], times = 40000000 / n;
    struct timespec a, z;
    clock_gettime(CLOCK_MONOTONIC, &a);
    for (int t = 0; t < times; t++) {
      float c[] = {t % 7 * 0.4f, t % 5 * 0.4f, 1, 0.001f, 0.002f, 0.003f};
      lay(n, left, r, g, b, u, v, c);
      if (t % 64 == 0) for (int i = 0; i < n; i++) left[i] = 1;
    }
    clock_gettime(CLOCK_MONOTONIC, &z);
    printf("run of %3d: %.2f ns a light\n", n, ((z.tv_sec - a.tv_sec) * 1e9 + (z.tv_nsec - a.tv_nsec)) / n / times);
  }
  return r[0] < 0;
}
