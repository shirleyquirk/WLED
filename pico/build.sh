#!/bin/sh
# Builds the Pico W's firmware. Usage: build.sh BUILD_FOLDER
# Needs PICO_SDK_PATH, Nim, CMake and arm-none-eabi-gcc.
set -e
cd "$(dirname "$0")"
rm -rf "$1/c"; mkdir -p "$1/c"         # old generated files would be linked in too
out=$(cd "$1" && pwd)
nim c -c --cpu:arm --os:any --nimcache:"$out/c" --passC:-Isrc src/rig.nim
board/roots.sh board/roots.pem > "$out/c/roots.der"
cmake -S board -B "$out" -DNIM_C="$out/c" -DCMAKE_BUILD_TYPE=Release \
  -DNIM_LIB="$(nim --verbosity:0 --eval:'import std/compilesettings; echo querySetting(libPath)')"
cmake --build "$out" -j "$(nproc)"
