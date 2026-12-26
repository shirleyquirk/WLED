// Link-time shims that let unmodified WLED run in Espressif's QEMU:
// WiFi init fails cleanly, and Ethernet uses QEMU's OpenCores MAC.
#include "wled.h"
extern "C" {
#include "esp_eth.h"
#include "esp_wifi.h"
#include "esp_partition.h"
esp_eth_mac_t *esp_eth_mac_new_openeth(const eth_mac_config_t *config);
esp_err_t __wrap_esp_wifi_init(const wifi_init_config_t *) { return ESP_FAIL; }
esp_err_t __wrap_esp_wifi_ap_get_sta_list(wifi_sta_list_t *l) { l->num = 0; return ESP_OK; }
#define TRACE(x) ({ auto r_ = (x); DEBUG_PRINTF_P("qemu: " #x " -> 0x%x\n", (unsigned)r_); r_; })
esp_err_t __real_esp_eth_driver_install(const esp_eth_config_t *c, esp_eth_handle_t *h);
esp_err_t __wrap_esp_eth_driver_install(const esp_eth_config_t *c, esp_eth_handle_t *h) { esp_log_level_set("*", ESP_LOG_INFO); return TRACE(__real_esp_eth_driver_install(c, h)); }
esp_err_t __real_esp_eth_start(esp_eth_handle_t h);
esp_err_t __wrap_esp_eth_start(esp_eth_handle_t h) { return TRACE(__real_esp_eth_start(h)); }
esp_err_t __real_esp_netif_attach(esp_netif_t *n, esp_netif_iodriver_handle h);
esp_err_t __wrap_esp_netif_attach(esp_netif_t *n, esp_netif_iodriver_handle h) { return TRACE(__real_esp_netif_attach(n, h)); }
esp_eth_mac_t *__wrap_esp_eth_mac_new_esp32(const eth_mac_config_t *c) { return TRACE(esp_eth_mac_new_openeth(c)); }
esp_eth_phy_t *__wrap_esp_eth_phy_new_lan87xx(const eth_phy_config_t *c) {
  eth_phy_config_t p = *c; p.phy_addr = 1; p.reset_gpio_num = -1; p.autonego_timeout_ms = 100;
  return TRACE(esp_eth_phy_new_dp83848(&p));
}
// Reading stored files through the memory map. The usual way stops the cache and the other core for
// every few bytes, which takes QEMU so long that uploads time out. Writing is as WLED does it.
esp_err_t __real_esp_partition_read(const esp_partition_t *p, size_t at, void *to, size_t size);
esp_err_t __wrap_esp_partition_read(const esp_partition_t *p, size_t at, void *to, size_t size) {
  static const uint8_t *files = nullptr;
  static spi_flash_mmap_handle_t handle;
  if (p->type != ESP_PARTITION_TYPE_DATA || p->subtype != ESP_PARTITION_SUBTYPE_DATA_SPIFFS || at > p->size || size > p->size - at)
    return __real_esp_partition_read(p, at, to, size);
  if (!files && esp_partition_mmap(p, 0, p->size, SPI_FLASH_MMAP_DATA, (const void **)&files, &handle) != ESP_OK)
    return __real_esp_partition_read(p, at, to, size);
  memcpy(to, files + at, size);
  return ESP_OK;
}
}
// Any stored file, wsec.json with its pretend passwords too, which WLED itself
// won't show. For the round trip test, to compare what's stored.
class QemuUsermod : public Usermod {
 public:
  void setup() override {
    server.on("/emulator/file", HTTP_GET, [](AsyncWebServerRequest* request) {
      const String path = request->arg("path");
      if (WLED_FS.exists(path)) request->send(WLED_FS, path, "application/octet-stream");
      else request->send(404);
    });
  }
  void loop() override {}
};
static QemuUsermod qemu_usermod;
REGISTER_USERMOD(qemu_usermod);
