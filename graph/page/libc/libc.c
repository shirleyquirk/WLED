// The few C functions that Nim's code calls, for a page. Memory is never given back: each patch gets a fresh module.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern unsigned char __heap_base;
static size_t next;

void *malloc(size_t n) {
  if (!next) next = (size_t)&__heap_base;
  size_t at = (next + 15) & ~(size_t)15, end = at + 16 + n, have = (size_t)__builtin_wasm_memory_size(0) << 16;
  if (end < n) return 0;
  if (end > have && __builtin_wasm_memory_grow(0, (end - have + 65535) >> 16) == (size_t)-1) return 0;
  *(size_t *)at = n;               // for realloc
  next = end;
  return (void *)(at + 16);
}
void *calloc(size_t n, size_t size) {
  void *a = n && size > SIZE_MAX / n ? 0 : malloc(n * size);
  return a ? memset(a, 0, n * size) : 0;
}
void *realloc(void *old, size_t n) {
  if (!old) return malloc(n);
  size_t had = *(size_t *)((char *)old - 16);
  if (n <= had) return old;
  void *a = malloc(n);
  return a ? memcpy(a, old, had) : 0;
}
void free(void *old) { (void)old; }

void *memcpy(void *to, const void *from, size_t n) { return __builtin_memcpy(to, from, n); }    // one instruction each
void *memmove(void *to, const void *from, size_t n) { return __builtin_memmove(to, from, n); }
void *memset(void *to, int c, size_t n) { return __builtin_memset(to, c, n); }
int memcmp(const void *a, const void *b, size_t n) {
  const unsigned char *p = a, *q = b;
  for (; n; n--, p++, q++) if (*p != *q) return *p - *q;
  return 0;
}
void *memchr(const void *a, int c, size_t n) {
  for (const unsigned char *p = a; n; n--, p++) if (*p == (unsigned char)c) return (void *)p;
  return 0;
}
size_t strlen(const char *s) { size_t n = 0; while (s[n]) n++; return n; }
int strcmp(const char *a, const char *b) { while (*a && *a == *b) a++, b++; return *(const unsigned char *)a - *(const unsigned char *)b; }

FILE *stdout, *stderr;
size_t fwrite(const void *from, size_t size, size_t n, FILE *to) { (void)from; (void)size; (void)to; return n; }
int fflush(FILE *f) { (void)f; return 0; }
_Noreturn void exit(int code) { (void)code; __builtin_trap(); }
_Noreturn void abort(void) { __builtin_trap(); }

// clang asks for this to notice when a 64-bit product is too big.
__int128 __multi3(__int128 a, __int128 b) {
  uint64_t p = (uint64_t)a, q = (uint64_t)b, m = 0xffffffff;
  uint64_t ll = (p & m) * (q & m), lh = (p & m) * (q >> 32), hl = (p >> 32) * (q & m), hh = (p >> 32) * (q >> 32);
  uint64_t mid = (ll >> 32) + (lh & m) + (hl & m);
  uint64_t high = hh + (lh >> 32) + (hl >> 32) + (mid >> 32) + (uint64_t)(a >> 64) * q + p * (uint64_t)(b >> 64);
  return (__int128)(((unsigned __int128)high << 64) | (mid << 32) | (ll & m));
}
