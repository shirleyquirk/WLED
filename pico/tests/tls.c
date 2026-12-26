// Shakes hands with a server on this computer, using the Pico W's own Mbed TLS
// settings. Usage: tls PORT HOSTNAME. Says "ok" or why not, and the most heap used.
#include <arpa/inet.h>
#include <malloc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <unistd.h>
#include "mbedtls/platform.h"
#include "mbedtls/ssl.h"
#include "roots.h"

static size_t now, most;
static void *count_calloc(size_t n, size_t k) { void *p = calloc(n, k); now += malloc_usable_size(p); if (now > most) most = now; return p; }
static void count_free(void *p) { now -= malloc_usable_size(p); free(p); }
static int rng(void *a, unsigned char *to, size_t n) { return getrandom(to, n, 0) != (ssize_t)n; }
int mbedtls_hardware_poll(void *a, unsigned char *to, size_t n, size_t *got) { *got = n; return rng(0, to, n); }
static int tx(void *s, const unsigned char *p, size_t n) { return send(*(int *)s, p, n, MSG_NOSIGNAL); }
static int rx(void *s, unsigned char *p, size_t n) { int k = recv(*(int *)s, p, n, 0); return k > 0 ? k : -1; }

int main(int argc, char **argv) {
  mbedtls_platform_set_calloc_free(count_calloc, count_free);
  mbedtls_x509_crt roots;
  if (!roots_load(&roots)) return puts("bad roots"), 1;
  int count = 0;
  for (mbedtls_x509_crt *c = &roots; c; c = c->next) count++;
  printf("%d roots, heap %zu; ", count, now);
  if (argc < 3) return puts(""), 0;
  mbedtls_ssl_config conf;
  mbedtls_ssl_context ssl;
  mbedtls_ssl_config_init(&conf);
  mbedtls_ssl_init(&ssl);
  mbedtls_ssl_config_defaults(&conf, MBEDTLS_SSL_IS_CLIENT, MBEDTLS_SSL_TRANSPORT_STREAM, MBEDTLS_SSL_PRESET_DEFAULT);
  mbedtls_ssl_conf_authmode(&conf, MBEDTLS_SSL_VERIFY_REQUIRED);
  mbedtls_ssl_conf_rng(&conf, rng, NULL);
  mbedtls_ssl_conf_ca_chain(&conf, &roots, NULL);
  int s = socket(AF_INET, SOCK_STREAM, 0);
  struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons(atoi(argv[1])), .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
  if (connect(s, (void *)&a, sizeof a)) return puts("nobody there"), 1;
  if (mbedtls_ssl_setup(&ssl, &conf) || mbedtls_ssl_set_hostname(&ssl, argv[2])) return puts("setup failed"), 1;
  mbedtls_ssl_set_bio(&ssl, &s, tx, rx, NULL);
  int e = mbedtls_ssl_handshake(&ssl);
  char why[200] = "";
  if (mbedtls_ssl_get_verify_result(&ssl) != -1u) mbedtls_x509_crt_verify_info(why, sizeof why, "", mbedtls_ssl_get_verify_result(&ssl));
  if (e) printf("refused -0x%x %s", -e, strtok(why, "\n") ? why : "no shared settings");
  else printf("ok %s", mbedtls_ssl_get_ciphersuite(&ssl));
  printf("; heap most %zu, after %zu\n", most, now);
  return e != 0;
}
