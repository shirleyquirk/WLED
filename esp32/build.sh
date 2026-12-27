#!/bin/sh
# Builds one of the test firmwares for a classic ESP32 with 4 MB of flash.
#
#   build.sh proof|errors|json|baseline BUILD_FOLDER
#
# The result is BUILD_FOLDER/full.bin, for address 0. Needs ESP-IDF 5.5.7 set up
# (its export.sh run) and NIM, the folder of Nim 2.4.4. Optional:
#   OPT       how our own code is optimised, -O2 unless set
#   NIMFLAGS  more flags for Nim, such as -d:lib=ajson for the JSON comparison
set -e
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$2"; out=$(cd "$2" && pwd)
export APP="$1" OPT="${OPT:--O2}" IDF_COMPONENT_MANAGER=0
cmake -G Ninja -S "$here" -B "$out" -DIDF_TARGET=esp32 -DSDKCONFIG="$out/sdkconfig" $CMAKEFLAGS
ninja -C "$out"
python "$here/emulator.py" "$out" --join
