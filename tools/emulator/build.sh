#!/bin/bash
# Builds a WLED checkout so that it runs in an emulated ESP32 (Espressif's QEMU).
#
#   tools/emulator/build.sh <WLED checkout> <output folder> [usermods...]
#
# The same settings as the official ESP32 build, but for the network: Wi-Fi isn't
# emulated, so shim/ makes it fail cleanly and gives WLED QEMU's Ethernet instead.
# Makes firmware.bin, to update with, and flash.bin, a whole new controller.
# Writes only files that git ignores into the checkout, apart from a copy of
# tools/webui if it has none. No npm.
set -euo pipefail
export PLATFORMIO_SETTING_ENABLE_TELEMETRY=false
here=$(cd "$(dirname "$0")" && pwd); wled=$(cd "$1" && pwd); mkdir -p "$2"; out=$(cd "$2" && pwd); shift 2
override=$wled/platformio_override.ini
if [ -e "$override" ] && ! grep -q '^\[env:emulator\]' "$override"; then echo "Won't overwrite $override" >&2; exit 1; fi
[ -e "$wled/tools/webui/build.py" ] || cp -r "$here/../webui" "$wled/tools/webui"
python3 "$wled/tools/webui/build.py"
{
  echo "[platformio]
default_envs = emulator
[env:emulator]
extends = env:esp32dev
custom_usermods ="
  for mod in "$@"; do echo "  $mod"; done
  echo "  wled_qemu = symlink://$here/shim
build_flags = \${env:esp32dev.build_flags} -D WLED_USE_ETHERNET -D WLED_ETH_DEFAULT=2"
  for name in esp_wifi_init esp_eth_driver_install esp_eth_start esp_netif_attach esp_wifi_ap_get_sta_list esp_eth_mac_new_esp32 esp_eth_phy_new_lan87xx esp_partition_read; do
    echo "  -Wl,--wrap=$name"
  done
  # Every script but build_ui.py, which in stock WLED runs npm.
  echo "extra_scripts ="
  sed -n '/^extra_scripts *=/,/^[^ ]/p' "$wled/platformio.ini" | grep -v '^ *;' | grep -oE '(pre|post):pio-scripts/[A-Za-z0-9_-]+\.py' | grep -v build_ui | sed 's/^/  /'
} > "$override"
(cd "$wled" && pio run -e emulator)
cp "$wled/.pio/build/emulator/firmware.bin" "$out/"
python3 - "$wled/.pio/build/emulator" "${PLATFORMIO_CORE_DIR:-$HOME/.platformio}/packages/framework-arduinoespressif32/tools/partitions/boot_app0.bin" "$out/flash.bin" <<'P'
import sys
built, app0, out = sys.argv[1:]
flash = bytearray(b"\xff" * 0x400000)
for at, name in (0x1000, built + "/bootloader.bin"), (0x8000, built + "/partitions.bin"), (0xe000, app0), (0x10000, built + "/firmware.bin"):
    data = open(name, "rb").read()
    flash[at:at + len(data)] = data
open(out, "wb").write(flash)
P
