#pragma once
#include <stddef.h>
void *malloc(size_t n);
void *calloc(size_t n, size_t size);
void *realloc(void *old, size_t n);
void free(void *old);
_Noreturn void exit(int code);
_Noreturn void abort(void);
