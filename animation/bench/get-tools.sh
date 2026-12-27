#!/bin/sh
# Fetches everything the bench needs into bench/tools, about 5 minutes. x86-64 Linux, Python 3.13.
set -eu
cd "$(dirname "$0")"; here=$PWD; mkdir -p tools; cd tools
get() { curl -sSLf -o "$1" "$2"; echo "$3  $1" | sha256sum -c; tar xf "$1"; rm "$1"; }
clone() { # folder, repository, tag, the commit it must be
  git clone -q --depth 1 -b "$3" "$2" "$1" 2>/dev/null
  test "$(git -C "$1" rev-parse HEAD)" = "$4" || { echo "$1 is not the commit expected"; exit 1; }; }
R=https://github.com/espressif
get x.tar.xz $R/crosstool-NG/releases/download/esp-14.4.0_20261030/xtensa-esp-elf-14.4.0_20261030-x86_64-linux-gnu.tar.xz affc6bad2249c80bf08d524af49d81bcc0fb49f0f47fccd6c7283af6d99a7e0a
get q.tar.xz $R/qemu/releases/download/esp-develop-9.2.2-20260417/qemu-xtensa-softmmu-esp_develop_9.2.2_20260417-x86_64-linux-gnu.tar.xz 0eecb2a34a5586c0e59110f77b9343b7b336e82fdb0e1a30e1dc1bab8a547e35
mkdir -p romelf; cd romelf
get r.tar.gz $R/esp-rom-elfs/releases/download/20260528/esp-rom-elfs-20260528.tar.gz caa463d3cbef2430a5a35847c1d9f2f152403b17a802050927ff60c8da54fe46
cd ..
clone nim https://github.com/nim-lang/Nim v2.4.4 fb70e19b9ad56e973408e95ddbf90eced9c41ce9
clone idf $R/esp-idf v5.5.7 90072eb93770b5edeea9fe97456a240fc71645fd
clone esptool $R/esptool v4.11.0 fd42239ccc17ee244aeb1d6a1b870700894d0199
(cd idf/components && git submodule update -q --init --depth 1 bootloader/subproject/components/micro-ecc/micro-ecc heap/tlsf \
  mbedtls/mbedtls json/cJSON lwip/lwip unity/unity spiffs/spiffs mqtt/esp-mqtt protobuf-c/protobuf-c esp_phy/lib esp_wifi/lib esp_coex/lib)
python3 -m venv venv
venv/bin/pip install -q --only-binary :all: --require-hashes -r "$here/requirements.txt"
(cd nim && sh build_all.sh > ../nim.log 2>&1)
echo "tools ready"
