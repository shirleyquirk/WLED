#include <math.h>
#include <stdio.h>
float sparks; void step(void); static float got[576], want[576], old[576]; static int i;
void cell(float v) { (void)v; }
/* The new cell is what step() has just appended, so follow it by asking for the same sums done plainly. */
static float at(int k) { return k < 0 || k >= 576 ? 0 : old[k]; }
extern float newest(void);
int main(void) { float worst = 0, sum = 0; for (int t = 0; t < 20; t++) { for (i = 0; i < 576; i++) { sparks = i < 24 ? (i * 7 + t) % 5 / 5.f : 0; step(); got[i] = newest();
  float w = .2325f * ((i >= 24 ? at(i - 24) : t ? got[0], NAN : 0) + (i ? at(i - 1) : NAN) + (i < 575 ? at(i + 1) : NAN) + (i < 552 ? at(i + 24) : NAN)); want[i] = w > sparks ? w : sparks;
  if (i >= 24 && i < 552 && !isnan(want[i])) { worst = fmaxf(worst, fabsf(want[i] - got[i])); sum += got[i]; } } for (i = 0; i < 576; i++) old[i] = got[i]; } printf("copilot canvas: worst difference %g, light %g\n", worst, sum); }
