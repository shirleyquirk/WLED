#!/bin/sh
# Builds the rig for this computer. Usage: build_host.sh OUTPUT     Needs PICO_SDK_PATH and Nim.
set -e
cd "$(dirname "$0")/.."
m=$PICO_SDK_PATH/lib/mbedtls
c=$(mktemp -d)
nim c -c --nimcache:"$c" --passC:-Isrc src/rig.nim
cc -g -O1 -Wall -Wno-unused -Wno-discarded-qualifiers -fsanitize=address,undefined -fno-sanitize-recover=undefined -DMBEDTLS_ALLOW_PRIVATE_ACCESS \
  -Isrc -I"$m/include" -I"$(nim --verbosity:0 --eval:'import std/compilesettings; echo querySetting(libPath)')" \
  -o "$1" "$c"/*.c src/hash.c tests/hal_host.c "$m"/library/md5.c "$m"/library/sha256.c "$m"/library/platform_util.c "$m"/library/constant_time.c
