// Everything the rig needs from the machine under it. board/ has the Pico W's
// version; tests/ has one for an ordinary computer.
#pragma once
#include <stdbool.h>
#include <stdint.h>

uint32_t hal_ms(void);
void hal_poll(void);                       // lets the network and USB work; call it often
void hal_random(uint8_t *to, int n);
void hal_restart(void);

typedef struct {
  char wifi_name[33], wifi_password[65], relay[128], claude_hash[65], rig_key[65];
} settings_t;
void hal_load(settings_t *s);              // all zero if nothing was saved
void hal_save(const settings_t *s);
bool hal_wifi_up(void);

// TLS connections to port 443, certificate checked. Two at once: 0 and 1.
enum { NET_CLOSED, NET_OPENING, NET_OPEN };
void hal_net_open(int slot, const char *host);
int hal_net_state(int slot);               // closed only once everything was read
int hal_net_read(int slot, void *to, int n);
int hal_net_write(int slot, const void *from, int n);   // how many were taken
void hal_net_close(int slot);

int hal_console_read(void);                // next character typed over USB, or -1
void hal_console_write(const char *s, int n);

// Test boards, 0 to 4. One serial port, given to one board at a time.
void hal_uart_open(int board, uint32_t baud);
void hal_uart_baud(uint32_t baud);
int hal_uart_read(void *to, int n);
void hal_uart_write(const void *from, int n);
void hal_uart_close(void);
void hal_lines(int board, bool reset_low, bool boot_low);
bool hal_powered(int board);               // the board holds its serial line high

// Pulse capture on one of the inputs 0 to 2. Each word is one high pulse and the
// low after it, as counts of two clock cycles: high in the top 10 bits.
uint32_t hal_capture_hz(void);
void hal_capture_start(int input, uint32_t *to, int words);
bool hal_capture_done(void);
int hal_capture_stop(bool *high);          // how many words; whether the line is high now

typedef struct { uint32_t opaque[64]; } hash_t;
void hal_hash_start(hash_t *h, bool md5);  // SHA-256 otherwise
void hal_hash_add(hash_t *h, const void *from, int n);
void hal_hash_end(hash_t *h, uint8_t *to); // 32 bytes, or 16 for MD5
