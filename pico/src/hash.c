// SHA-256 and MD5 from Mbed TLS, for both the Pico W and the tests.
#include "hal.h"
#include "mbedtls/md5.h"
#include "mbedtls/sha256.h"

typedef union {
  hash_t h;
  struct { bool md5; union { mbedtls_md5_context m; mbedtls_sha256_context s; }; };
} ctx;
_Static_assert(sizeof(ctx) == sizeof(hash_t), "hash_t is too small");

void hal_hash_start(hash_t *h, bool md5) {
  ctx *c = (ctx *)h;
  c->md5 = md5;
  if (md5) { mbedtls_md5_init(&c->m); mbedtls_md5_starts(&c->m); }
  else { mbedtls_sha256_init(&c->s); mbedtls_sha256_starts(&c->s, 0); }
}

void hal_hash_add(hash_t *h, const void *from, int n) {
  ctx *c = (ctx *)h;
  if (c->md5) mbedtls_md5_update(&c->m, from, n); else mbedtls_sha256_update(&c->s, from, n);
}

void hal_hash_end(hash_t *h, uint8_t *to) {
  ctx *c = (ctx *)h;
  if (c->md5) mbedtls_md5_finish(&c->m, to); else mbedtls_sha256_finish(&c->s, to);
}
