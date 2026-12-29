#include "player.h"
#include "shows.h"
#include <stdio.h>
#include <stdlib.h>
static show_t s; static uint8_t rgb[3 * 90 * 90]; static float X[8100], Y[8100], H[8100];
static void one(const char *n, const uint8_t *b, size_t z, int side) { showLoad(&s, b, z, 8100);
  for (int i = 0; i < 8100; i++) { X[i] = (i % 90 * 2 + 1) / 90.f - 1; float v = ((89 - i / 90) * 2 + 1) / 90.f - 1; Y[i] = side ? 0 : v; H[i] = (v + 1) / 2; }
  for (int t = 0; t < 60; t++) { showTick(&s, 5 + t * .04f, .04f, X, Y, H, 8100, rgb); if (t % 8 == 3) fwrite(rgb, 1, sizeof rgb, stdout); } showFree(&s); }
int main(void) { one("halftone", halftone_b, sizeof halftone_b, 0); one("comets", comets_b, sizeof comets_b, 0); one("fire", fire_b, sizeof fire_b, 1); one("swell", swell_b, sizeof swell_b, 0); one("haze", haze_b, sizeof haze_b, 1); one("tree", tree_b, sizeof tree_b, 1); }
