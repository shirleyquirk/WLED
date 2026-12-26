// Sends the engine's memory through effect.cpp, to measure and limit it.
#pragma once
#include <cmath>
#include <stdlib.h>
extern "C" {
void* engineMalloc(size_t bytes);
void* engineCalloc(size_t count, size_t bytes);
void* engineRealloc(void* old, size_t bytes);
void engineFree(void* old);
}
#define malloc engineMalloc
#define calloc engineCalloc
#define realloc engineRealloc
#define free engineFree
