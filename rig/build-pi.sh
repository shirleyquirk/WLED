#!/bin/sh
# Builds the rig for a 64-bit Raspberry Pi, as one file that needs no libraries.
# Usage: ./build-pi.sh OUTPUT      Needs Nim 2.4 and gcc-aarch64-linux-gnu.
set -e
cd "$(dirname "$0")"
gcc=aarch64-linux-gnu-gcc
nim c --hints:off -d:release --cpu:arm64 --os:linux \
  --arm64.linux.gcc.exe:$gcc --arm64.linux.gcc.linkerexe:$gcc \
  --passL:-static --passL:-s -o:"$1" src/rig.nim
