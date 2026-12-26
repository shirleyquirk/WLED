// The rig on an ordinary computer, for tests. TLS becomes plain TCP to local
// stand-ins, the console is stdin and stdout, and a test board is a TCP port
// that also takes the reset and boot lines (see e2e.py).
#include "hal.h"
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/random.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>
#include "mbedtls/md5.h"
#include "mbedtls/sha256.h"

static int env(const char *k) { return atoi(getenv(k)); }
uint32_t hal_ms(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000 + t.tv_nsec / 1000000; }
void hal_poll(void) { static int n; if (++n % 8 == 0) usleep(200); }
void hal_random(uint8_t *to, int n) { if (getrandom(to, n, 0) != n) abort(); }
void hal_restart(void) { exit(0); }
bool hal_wifi_up(void) { return true; }

void hal_load(settings_t *s) {
  memset(s, 0, sizeof *s);
  FILE *f = fopen(getenv("RIG_SETTINGS"), "rb");
  if (f) { if (fread(s, sizeof *s, 1, f) != 1) memset(s, 0, sizeof *s); fclose(f); }
}
void hal_save(const settings_t *s) { FILE *f = fopen(getenv("RIG_SETTINGS"), "wb"); fwrite(s, sizeof *s, 1, f); fclose(f); }

static int dial(int port) {
  int s = socket(AF_INET, SOCK_STREAM, 0), one = 1;
  struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons(port), .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
  if (connect(s, (void *)&a, sizeof a)) { close(s); return -1; }
  setsockopt(s, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
  fcntl(s, F_SETFL, O_NONBLOCK);
  return s;
}
static int take(int s, void *to, int n) { int k = s < 0 ? -1 : recv(s, to, n, MSG_NOSIGNAL); return k == 0 ? -1 : k < 0 ? (errno == EAGAIN ? 0 : -1) : k; }

static int net[2] = {-1, -1};
void hal_net_open(int slot, const char *host) { hal_net_close(slot); net[slot] = dial(env(slot ? "GITHUB_PORT" : "RELAY_PORT")); }
int hal_net_state(int slot) { char c; int k = net[slot] < 0 ? 0 : recv(net[slot], &c, 1, MSG_PEEK); return net[slot] < 0 || k == 0 || (k < 0 && errno != EAGAIN) ? NET_CLOSED : NET_OPEN; }
int hal_net_read(int slot, void *to, int n) { int k = take(net[slot], to, n); return k < 0 ? 0 : k; }
int hal_net_write(int slot, const void *from, int n) { int k = send(net[slot], from, n, MSG_NOSIGNAL); return k < 0 ? 0 : k; }
void hal_net_close(int slot) { if (net[slot] >= 0) close(net[slot]); net[slot] = -1; }

int hal_console_read(void) { struct pollfd p = {.fd = 0, .events = POLLIN}; unsigned char c; return poll(&p, 1, 0) == 1 && read(0, &c, 1) == 1 ? c : -1; }
void hal_console_write(const char *s, int n) { if (write(1, s, n) < 0) exit(1); }

static int uart = -1, lines = -1;
void hal_uart_open(int board, uint32_t baud) { hal_uart_close(); if (board == 0) uart = dial(env("BOARD_PORT")); }
void hal_uart_baud(uint32_t baud) {}
int hal_uart_read(void *to, int n) { return take(uart, to, n); }
void hal_uart_write(const void *from, int n) {
  for (const char *p = from; n > 0;) { int k = uart < 0 ? n : send(uart, p, n, MSG_NOSIGNAL); if (k > 0) { p += k; n -= k; } else if (errno != EAGAIN) return; }
}
void hal_uart_close(void) { if (uart >= 0) close(uart); uart = -1; }
void hal_lines(int board, bool reset_low, bool boot_low) {
  if (board) return;
  if (lines < 0) { lines = dial(env("LINES_PORT")); fcntl(lines, F_SETFL, 0); }
  char c = '0' + reset_low + 2 * boot_low;
  if (send(lines, &c, 1, MSG_NOSIGNAL) != 1 || recv(lines, &c, 1, 0) != 1) abort();
}
bool hal_powered(int board) { return board == 0; }

// The words come from a file that capture_sim.py made with the real program.
static uint32_t *into; static int each;
uint32_t hal_capture_hz(void) { return 125000000; }
void hal_capture_start(unsigned inputs, uint32_t *to, int words) { into = to; each = words; }
bool hal_capture_done(void) { return false; }
void hal_capture_stop(int counts[3], bool level[3]) {
  memset(counts, 0, 3 * sizeof(int)); memset(level, 0, 3);
  FILE *f = fopen(getenv("CAPTURE_FILE"), "rb");
  if (f) { counts[1] = fread(into + each, 4, each, f); fclose(f); }
  level[2] = true;
}

typedef union { hash_t h; struct { bool md5; union { mbedtls_md5_context m; mbedtls_sha256_context s; }; }; } ctx;
_Static_assert(sizeof(ctx) == sizeof(hash_t), "hash_t is too small");
void hal_hash_start(hash_t *h, bool md5) { ctx *c = (void *)h; c->md5 = md5; if (md5) { mbedtls_md5_init(&c->m); mbedtls_md5_starts(&c->m); } else { mbedtls_sha256_init(&c->s); mbedtls_sha256_starts(&c->s, 0); } }
void hal_hash_add(hash_t *h, const void *p, int n) { ctx *c = (void *)h; if (c->md5) mbedtls_md5_update(&c->m, p, n); else mbedtls_sha256_update(&c->s, p, n); }
void hal_hash_end(hash_t *h, uint8_t *to) { ctx *c = (void *)h; if (c->md5) mbedtls_md5_finish(&c->m, to); else mbedtls_sha256_finish(&c->s, to); }

extern void NimMain(void), rig_start(void), rig_step(void);
int main(void) { NimMain(); rig_start(); for (;;) rig_step(); }
