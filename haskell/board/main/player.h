/* Runs a show sent from the page. See Program.hs for the layout. */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
enum { BATCH = 32, SCALARS = 224, SLOTS = 32, PHASES = 16, TABLES = 16, PASSES = 8, ACROSS = 64 };
typedef struct { float period; int count; const float *notes; } table_t;
typedef uint16_t cell_t[4];                                 /* red, green, blue, cover */
typedef struct {
    const uint8_t *frame, *light, *out;
    bool diffused;                                          /* a canvas in fewer shades */
    bool lights;                                            /* keeps one for each light, not a canvas */
    int across, frameLen, lightLen, now;
    table_t tables[TABLES];
    float *scalar, phase[PHASES];
    cell_t *front, *back;                                   /* the last tick, and the one being worked out */
} pass_t;
typedef struct {
    int passes, lights;
    pass_t pass[PASSES];
    float slot[SLOTS - 3][BATCH];
} show_t;
/* False if it isn't a show the player can run safely, or there's no memory. Call showFree either way. */
bool showLoad(show_t *s, const uint8_t *b, size_t size, int lights);
void showFree(show_t *s);
/* One tick. All the lights, no more than were loaded for, from their places in the room. */
void showTick(show_t *s, float now, float dt, const float *x, const float *y, const float *height, int n, uint8_t *rgb);
