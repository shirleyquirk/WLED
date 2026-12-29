/* Drop in for main/main.c to compare the player with plain compiled C. */
/* The canvas half of fire and comets, by the player and as ordinary compiled C doing the same sums. */
#include <math.h>
#include <stdio.h>
#include <string.h>
#include "esp_timer.h"
#include "sums.h"
#include "player.h"
#include "shows.h"
enum { T = 6 };
static float X[1], Y[1], H[1]; static uint8_t rgb[3]; static show_t s;
typedef float f4[4]; static f4 A[900], B[900], *front = A, *back = B;
static inline float at(const f4 *c, int n, int i, int j, int p) { return i < 0 || j < 0 || i >= n || j >= n ? 0 : c[j * n + i][p]; }
static inline void look4(const f4 *c, int n, float u, float v, float *o) {
  u = (u + 1) * .5f * n + .5f; v = (v + 1) * .5f * n + .5f; if (!(u > 0 && v > 0 && u < n + 1 && v < n + 1)) { memset(o, 0, 16); return; }
  int i = u, j = v; float fu = u - i, fv = v - j; i--; j--; float a = (1-fu)*(1-fv), b = fu*(1-fv), d = (1-fu)*fv, e = fu*fv;
  if (i >= 0 && j >= 0 && i + 1 < n && j + 1 < n) { const float *p = c[j*n+i], *q = p + 4, *r = p + 4*n, *t = r + 4; for (int k = 0; k < 4; k++) o[k] = a*p[k]+b*q[k]+d*r[k]+e*t[k]; }
  else for (int k = 0; k < 4; k++) o[k] = a*at(c,n,i,j,k)+b*at(c,n,i+1,j,k)+d*at(c,n,i,j+1,k)+e*at(c,n,i+1,j+1,k); }
static void fire(float now) { enum { n = 24 }; for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) { float u = (2*i+1)/(float)n-1, v = (2*j+1)/(float)n-1, o[4], q[4] = {0};
    static const float D[4][2] = {{.06f,0},{-.06f,0},{0,.06f},{0,-.06f}}; for (int k = 0; k < 4; k++) { look4(front, n, u - D[k][0], v - .08f - D[k][1], o); for (int p = 0; p < 4; p++) q[p] += o[p]; }
    float g = v < -.85f ? higher(0, lower(1, 3*noise(u*4, now*3) - .8f)) : 0; for (int p = 0; p < 4; p++) back[j*n+i][p] = higher(q[p] * .2325f, p == 3 ? 1 : g); } f4 *t = front; front = back; back = t; }
static void trail(float now) { enum { n = 30 }; float si = wave(now/2), co = wave(now/2+.25f); for (int j = 0; j < n; j++) for (int i = 0; i < n; i++) { float u = fabsf((2*i+1)/(float)n-1), v = (2*j+1)/(float)n-1;
    float a = u*co - v*si - .6f, b = u*si + v*co, g = higher(0, lower(1, 1.3f - 6*root(a*a+b*b))); float s4[4] = {1,.8f,.4f,g}; for (int p = 0; p < 4; p++) back[j*n+i][p] = higher(s4[p], front[j*n+i][p]*.9f); } f4 *t = front; front = back; back = t; }
#define PLAY(name) { showLoad(&s, name##_b, sizeof name##_b, 1); int64_t t = esp_timer_get_time(); for (int k = 0; k < T; k++) showTick(&s, k*.7f, .04f, X, Y, H, 1, rgb); a = (esp_timer_get_time()-t)/4/T; showFree(&s); }
#define REAL(name) { int64_t t = esp_timer_get_time(); for (int k = 0; k < T; k++) name(k*.7f); b = (esp_timer_get_time()-t)/4/T; }
volatile float sink;
void app_main(void) { long long a, b; PLAY(fire) REAL(fire) sink = front[99][1]; printf("BENCH fire canvas: player %lld, compiled %lld\n", a, b); PLAY(comets) REAL(trail) sink = front[99][1]; printf("BENCH comets canvas: player %lld, compiled %lld\nBENCH done\n", a, b); }
