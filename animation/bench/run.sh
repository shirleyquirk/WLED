#!/bin/sh
# Builds bench.nim for the ESP32 and counts its instructions in the emulator. Run get-tools.sh first.
set -eu
cd "$(dirname "$0")"; T=$PWD/tools
export IDF_PATH="$T/idf" NIM="$T/nim" ESP_ROM_ELF_DIR="$T/romelf/" PYTHONPATH="$T/esptool" IDF_COMPONENT_MANAGER=0 ESP_IDF_VERSION=5.5.7
export PATH="$T/venv/bin:$T/xtensa-esp-elf/bin:$PATH"
[ -f build/build.ninja ] || cmake -G Ninja -B build -DIDF_TARGET=esp32 -DPYTHON="$T/venv/bin/python" -DPYTHON_DEPS_CHECKED=1 > build.log 2>&1 || { tail -20 build.log; exit 1; }
cmake --build build > build.log 2>&1 || { tail -20 build.log; exit 1; }
python3 run.py build "$T/qemu/bin/qemu-system-xtensa"
