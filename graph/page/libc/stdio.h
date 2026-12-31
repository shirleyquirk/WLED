#pragma once
#include <stddef.h>
typedef struct FILE FILE;
extern FILE *stdout, *stderr;
size_t fwrite(const void *from, size_t size, size_t n, FILE *to);
int fflush(FILE *f);
