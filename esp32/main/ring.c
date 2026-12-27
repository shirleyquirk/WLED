#include "esp_attr.h"
#include <stdint.h>
RTC_NOINIT_ATTR uint32_t flog_mem[(32*64+16)/4];   // survives a reset, not a power cut
void c_calls(void (*cb)(void)){ cb(); }
