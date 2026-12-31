#!/bin/sh
# Fetches MicroHs into page/microhs, and builds its compiler: under a minute. Its web version comes ready-built in there.
set -eu
cd "$(dirname "$0")"
git -c advice.detachedHead=false clone -q --depth 1 -b v0.18.6.0 https://github.com/augustss/MicroHs.git microhs
test "$(git -C microhs rev-parse HEAD)" = 0e7cfed646519a2a2e40beb593c4a0acc4a1bbe3 || { echo "not the commit expected"; exit 1; }
make -s -C microhs bin/mhs
microhs/bin/mhs -Q microhs/generated/base.pkg microhs/base
