/* Runs a light sent from the page. See Program.hs for the layout. */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum { BATCH = 32, SCALARS = 224, SLOTS = 32, PHASES = 16, TABLES = 16 };
typedef struct { float period; int count; const float *notes; } table_t;
typedef struct {
    const uint8_t *frame, *light, *out;
    int frameLen, lightLen, now, vectors;
    table_t tables[TABLES];
    float scalar[SCALARS], phase[PHASES];
    float slot[SLOTS - 3][BATCH];
} player_t;
/* False if the program is not one the player can run safely. */
bool playerLoad(player_t *p, const uint8_t *b, size_t size);
void playerFrame(player_t *p, float now, float dt, const float *x, const float *y, const float *height, int n, uint8_t *rgb);
