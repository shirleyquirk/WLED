// The Pico W under the rig: WiFi and TLS, a USB console, reset and boot lines,
// one serial port shared by five boards, and three LED inputs.
#include "hal.h"
#include <string.h>
#include "capture.pio.h"
#include "hardware/clocks.h"
#include "hardware/dma.h"
#include "hardware/flash.h"
#include "hardware/structs/rosc.h"
#include "hardware/sync.h"
#include "hardware/uart.h"
#include "hardware/watchdog.h"
#include "lwip/altcp_tls.h"
#include "lwip/dns.h"
#include "mbedtls/platform_time.h"
#include "mbedtls/ssl.h"
#include "pico/cyw43_arch.h"
#include "pico/rand.h"
#include "pico/stdlib.h"
#include "roots.h"

// ---- Pins. Each board has four in a row: its RX, its TX, EN and BOOT (GPIO0).
enum { BOARDS = 5, INPUTS = 3, FIRST_INPUT = 20 };
static const uint8_t board_pin[BOARDS] = {0, 4, 8, 12, 16};
enum { TX, RX, EN, BOOT };
static uart_inst_t *uart_of(int board) { return board == 1 || board == 2 ? uart1 : uart0; }

// ---- Time, and staying alive
static uint32_t polled_at;

uint32_t hal_ms(void) { return to_ms_since_boot(get_absolute_time()); }
mbedtls_ms_time_t mbedtls_ms_time(void) { return to_ms_since_boot(get_absolute_time()); }

// Checking a certificate can take longer than the watchdog allows, so a timer
// feeds it for as long as the main loop has been around in the last minute.
static bool feed(repeating_timer_t *t) {
  if (hal_ms() - polled_at < 60000) watchdog_update();
  return true;
}

void hal_restart(void) {
  sleep_ms(100);                            // lets the console finish
  watchdog_reboot(0, 0, 0);
  for (;;) tight_loop_contents();
}

// ---- Random numbers for keys: raw bits from the ring oscillator, hashed
void hal_random(uint8_t *to, int n) {
  while (n > 0) {
    uint8_t raw[256], out[32];
    for (unsigned i = 0; i < sizeof raw * 8; i++) {
      raw[i / 8] = raw[i / 8] << 1 | (rosc_hw->randombit & 1);
      busy_wait_us(1);
    }
    rng_128_t more;
    get_rand_128(&more);
    hash_t h;
    hal_hash_start(&h, false);
    hal_hash_add(&h, raw, sizeof raw);
    hal_hash_add(&h, &more, sizeof more);
    hal_hash_end(&h, out);
    int k = n < 32 ? n : 32;
    memcpy(to, out, k);
    to += k;
    n -= k;
  }
}

int tls_seed(void *arg, unsigned char *to, size_t n) { hal_random(to, n); return 0; }

// ---- Settings, in the last 4 KB of flash. The mark is written last.
typedef struct { settings_t s; uint32_t mark; } saved_t;
enum { MARK = 0x52494732, SAVED_AT = PICO_FLASH_SIZE_BYTES - FLASH_SECTOR_SIZE };
static settings_t settings;                 // for WiFi
static uint32_t wifi_tried_at;

void hal_load(settings_t *s) {
  const saved_t *f = (const saved_t *)(XIP_BASE + SAVED_AT);
  if (f->mark == MARK) *s = f->s; else memset(s, 0, sizeof *s);
  settings = *s;
}

void hal_save(const settings_t *s) {
  static union { saved_t v; uint8_t pages[(sizeof(saved_t) + 255) / 256 * 256]; } b;
  b.v = (saved_t){*s, MARK};
  uint32_t irq = save_and_disable_interrupts();
  flash_range_erase(SAVED_AT, FLASH_SECTOR_SIZE);
  flash_range_program(SAVED_AT, b.pages, sizeof b.pages);
  restore_interrupts(irq);
  memset(&b, 0, sizeof b);
  bool new_wifi = strcmp(settings.wifi_name, s->wifi_name) || strcmp(settings.wifi_password, s->wifi_password);
  settings = *s;
  if (new_wifi) { cyw43_wifi_leave(&cyw43_state, CYW43_ITF_STA); wifi_tried_at = 0; }
}

// ---- WiFi
bool hal_wifi_up(void) { return cyw43_tcpip_link_status(&cyw43_state, CYW43_ITF_STA) == CYW43_LINK_UP; }

void hal_poll(void) {
  polled_at = hal_ms();
  cyw43_arch_poll();
  if (settings.wifi_name[0] && !hal_wifi_up() && (!wifi_tried_at || polled_at - wifi_tried_at > 20000)) {
    wifi_tried_at = polled_at | 1;
    bool open = !settings.wifi_password[0];
    cyw43_arch_wifi_connect_async(settings.wifi_name, open ? NULL : settings.wifi_password,
                                  open ? CYW43_AUTH_OPEN : CYW43_AUTH_WPA2_MIXED_PSK);
  }
}

// ---- TLS connections. lwIP's callbacks only ever run inside cyw43_arch_poll.
static struct {
  struct altcp_pcb *pcb;
  struct pbuf *rx;
  char host[128];
  uint8_t state;
  bool ended, resolving;
} net[2];
static mbedtls_x509_crt roots;
static struct altcp_tls_config *tls;

static void on_error(void *arg, err_t e) { net[(int)arg].pcb = NULL; }   // lwIP has freed it

static err_t on_data(void *arg, struct altcp_pcb *pcb, struct pbuf *p, err_t e) {
  int i = (int)arg;
  if (!p) net[i].ended = true;
  else if (net[i].rx) pbuf_cat(net[i].rx, p);
  else net[i].rx = p;
  return ERR_OK;
}

static err_t on_connected(void *arg, struct altcp_pcb *pcb, err_t e) {
  if (e == ERR_OK) net[(int)arg].state = NET_OPEN;
  return ERR_OK;
}

static void on_address(const char *host, const ip_addr_t *ip, void *arg) {
  int i = (int)arg;
  if (!net[i].resolving || strcmp(host, net[i].host)) return;   // closed since
  net[i].resolving = false;
  if (!ip || altcp_connect(net[i].pcb, ip, 443, on_connected) != ERR_OK) hal_net_close(i);
}

void hal_net_open(int i, const char *host) {
  hal_net_close(i);
  if (strlen(host) >= sizeof net[i].host) return;
  strcpy(net[i].host, host);
  struct altcp_pcb *pcb = net[i].pcb = altcp_tls_new(tls, IPADDR_TYPE_V4);
  if (!pcb) return;
  mbedtls_ssl_context *ssl = altcp_tls_context(pcb);
  if (mbedtls_ssl_set_hostname(ssl, host)) { hal_net_close(i); return; }
  altcp_arg(pcb, (void *)i);
  altcp_err(pcb, on_error);
  altcp_recv(pcb, on_data);
  net[i].state = NET_OPENING;
  net[i].resolving = true;
  ip_addr_t ip;
  err_t e = dns_gethostbyname(host, &ip, on_address, (void *)i);
  if (e == ERR_OK) on_address(host, &ip, (void *)i);
  else if (e != ERR_INPROGRESS) hal_net_close(i);
}

int hal_net_state(int i) {
  if (net[i].rx) return NET_OPEN;
  return !net[i].pcb || net[i].ended ? NET_CLOSED : net[i].state;
}

int hal_net_read(int i, void *to, int n) {
  if (!net[i].rx) return 0;
  n = pbuf_copy_partial(net[i].rx, to, n < 0xFFFF ? n : 0xFFFF, 0);
  net[i].rx = pbuf_free_header(net[i].rx, n);
  if (net[i].pcb) altcp_recved(net[i].pcb, n);
  return n;
}

int hal_net_write(int i, const void *from, int n) {
  if (!net[i].pcb || net[i].state != NET_OPEN) return 0;
  int room = altcp_sndbuf(net[i].pcb) - 128;                    // TLS adds its own bytes
  if (n > room) n = room;
  if (n > 1024) n = 1024;
  if (n <= 0 || altcp_write(net[i].pcb, from, n, TCP_WRITE_FLAG_COPY) != ERR_OK) return 0;
  altcp_output(net[i].pcb);
  return n;
}

void hal_net_close(int i) {
  if (net[i].rx) pbuf_free(net[i].rx);
  struct altcp_pcb *pcb = net[i].pcb;
  memset(&net[i], 0, sizeof net[i]);
  if (!pcb) return;
  altcp_arg(pcb, NULL);
  altcp_err(pcb, NULL);
  altcp_recv(pcb, NULL);
  if (altcp_close(pcb) != ERR_OK) altcp_abort(pcb);
}

// ---- Console
int hal_console_read(void) { int c = getchar_timeout_us(0); return c < 0 ? -1 : c; }
void hal_console_write(const char *s, int n) { for (int i = 0; i < n; i++) putchar(s[i]); }

// ---- Boards
static uart_inst_t *uart;
static int uart_board;
static uint8_t ring[4096];
static volatile unsigned ring_in, ring_out;

static void on_uart(void) {
  while (uart_is_readable(uart)) {
    uint8_t b = uart_getc(uart);
    if (ring_in - ring_out < sizeof ring) ring[ring_in++ % sizeof ring] = b;
  }
}

void hal_uart_open(int board, uint32_t baud) {
  hal_uart_close();
  uart = uart_of(board);
  uart_board = board;
  ring_in = ring_out = 0;
  uart_init(uart, baud);
  gpio_set_function(board_pin[board] + TX, GPIO_FUNC_UART);
  gpio_set_function(board_pin[board] + RX, GPIO_FUNC_UART);
  irq_set_exclusive_handler(UART_IRQ_NUM(uart), on_uart);
  irq_set_enabled(UART_IRQ_NUM(uart), true);
  uart_set_irq_enables(uart, true, false);
}

void hal_uart_baud(uint32_t baud) { uart_tx_wait_blocking(uart); uart_set_baudrate(uart, baud); }

int hal_uart_read(void *to, int n) {
  int k = 0;
  while (k < n && ring_out != ring_in) ((uint8_t *)to)[k++] = ring[ring_out++ % sizeof ring];
  return k;
}

void hal_uart_write(const void *from, int n) { if (uart) uart_write_blocking(uart, from, n); }

void hal_uart_close(void) {
  if (!uart) return;
  uart_tx_wait_blocking(uart);
  irq_set_enabled(UART_IRQ_NUM(uart), false);
  irq_remove_handler(UART_IRQ_NUM(uart), on_uart);
  uart_deinit(uart);
  gpio_set_function(board_pin[uart_board] + TX, GPIO_FUNC_SIO);   // not driven: a board may be off
  gpio_set_function(board_pin[uart_board] + RX, GPIO_FUNC_SIO);
  uart = NULL;
}

// Pulled low or let go, never driven high: the boards have their own pull-ups.
void hal_lines(int board, bool reset_low, bool boot_low) {
  gpio_set_dir(board_pin[board] + BOOT, boot_low);
  gpio_set_dir(board_pin[board] + EN, reset_low);
}

bool hal_powered(int board) { return gpio_get(board_pin[board] + RX); }

// ---- LED inputs, on PIO 0; the WiFi chip uses PIO 1
static int dma, program_at, pulses;
static uint32_t *words;
static uint watching;

uint32_t hal_capture_hz(void) { return clock_get_hz(clk_sys); }

void hal_capture_start(int input, uint32_t *to, int n) {
  watching = FIRST_INPUT + input;
  words = to;
  pulses = n;
  pio_sm_config c = capture_program_get_default_config(program_at);
  sm_config_set_in_pins(&c, watching);
  sm_config_set_jmp_pin(&c, watching);
  pio_sm_init(pio0, 0, program_at, &c);
  dma_channel_config d = dma_channel_get_default_config(dma);
  channel_config_set_read_increment(&d, false);
  channel_config_set_write_increment(&d, true);
  channel_config_set_dreq(&d, pio_get_dreq(pio0, 0, false));
  dma_channel_configure(dma, &d, to, &pio0->rxf[0], n, true);
  pio_sm_set_enabled(pio0, 0, true);
}

bool hal_capture_done(void) { return !dma_channel_is_busy(dma); }

int hal_capture_stop(bool *high) {
  pio_sm_set_enabled(pio0, 0, false);
  busy_wait_us(5);                          // the last words reach memory
  int n = pulses - (int)dma_channel_hw_addr(dma)->transfer_count;
  dma_channel_abort(dma);
  for (int i = 0; i < n; i++) words[i] ^= 0xFFFFFFFF;   // the program counts down
  *high = gpio_get(watching);
  return n;
}

// ----
extern void NimMain(void), rig_start(void), rig_step(void);

int main(void) {
  for (int b = 0; b < BOARDS; b++) for (int k = TX; k <= BOOT; k++) {
    gpio_init(board_pin[b] + k);            // an input that would pull low once driven
    if (k == RX) gpio_pull_down(board_pin[b] + k); else gpio_disable_pulls(board_pin[b] + k);
  }
  for (int i = 0; i < INPUTS; i++) { gpio_init(FIRST_INPUT + i); gpio_pull_down(FIRST_INPUT + i); }
  program_at = pio_add_program(pio0, &capture_program);
  pio_sm_claim(pio0, 0);
  dma = dma_claim_unused_channel(true);

  stdio_init_all();
  static repeating_timer_t timer;
  watchdog_enable(8000, true);
  add_repeating_timer_ms(1000, feed, NULL, &timer);

  if (cyw43_arch_init()) hal_restart();
  cyw43_arch_enable_sta_mode();
  cyw43_wifi_pm(&cyw43_state, CYW43_PERFORMANCE_PM);

  tls = altcp_tls_create_config_client(NULL, 0);
  if (!tls || !roots_load(&roots)) hal_restart();
  struct altcp_pcb *p = altcp_tls_new(tls, IPADDR_TYPE_V4);     // the only way to its settings
  mbedtls_ssl_conf_ca_chain((mbedtls_ssl_config *)((mbedtls_ssl_context *)altcp_tls_context(p))->conf, &roots, NULL);
  altcp_abort(p);

  NimMain();
  rig_start();
  for (;;) rig_step();
}
