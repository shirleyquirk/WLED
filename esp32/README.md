# Nim on plain ESP-IDF

Test firmwares for a classic ESP32: Nim 2.4.4 and ESP-IDF 5.5.7, with no Arduino,
PlatformIO, npm or Nim packages. They were written to find out what a Nim LED firmware
would take, and have only run on Espressif's emulator.

| | |
|---|---|
| `proof/` | Takes frames over HTTP (JSON) and DDP and draws Pacifica. `test_pacifica.nim` compares it with WLED's C++ byte for byte |
| `errors/` | Errors without exceptions, and a log that survives a crash |
| `json/` | `../json/pull.nim` against four other JSON libraries |
| `main/` | What the three share, and `baseline.c`, an empty app to subtract |
| `budget.py`, `budget.json` | Fails when the proof grows, uses more memory or gets slower than agreed. `--update` records new numbers |
| `littlefs-roundtrip.c` | Shows that settings storage has to stay on LittleFS disk format 2.0 |

## Building

    . $IDF_PATH/export.sh
    NIM=~/nim ./build.sh proof /tmp/proof      # or errors, json, baseline
    QEMU=qemu-system-xtensa python3 proof/check.py /tmp/proof

`/tmp/proof/full.bin` is the whole flash, for address 0. `.github/workflows/rig.yml` has
the exact versions and does all this in Espressif's Docker image.

- WiFi instead of the emulator's Ethernet: set `CONFIG_EXAMPLE_CONNECT_WIFI=y`. It
  builds, and hasn't been run.
- JSON comparison: `NIMFLAGS=-d:lib=pull`, `ajson`, `std`, `jsony` or `cjson`. For `jsony`,
  fetch treeform/jsony ce1ea84 and add its path. For `ajson`, set `ARDUINOJSON` to the
  folder with WLED's own copy.
- `littlefs-roundtrip.c` builds on a computer against littlefs v2.9.3 with `-DLFS_MULTIVERSION`.
- Link-time optimisation isn't used: 0.9 KB smaller and about 2% faster, but ESP-IDF 5.5
  doesn't support it and it can silently move code out of RAM.

## Measured in the emulator

Pacifica on 300 lights, thousand instructions a frame:

| | Nim | C++ | Firmware |
|---|---|---|---|
| `-Os` | 191 | 240 | 383 KB |
| `-O2` | 123 | 179 | 395 KB |
| `-O2`, helpers not marked `{.inline.}` | 224 | 179 | 394 KB |
| `-O3` | 122 | 118 | 406 KB |

JSON at `-Os`, reading a 506-byte WLED state and writing 580 bytes:

| | Flash | Memory | Read | Write |
|---|---|---|---|---|
| `pull.nim` | 5.8 KB | none | 15k | 8k |
| ArduinoJson, WLED's copy | 13.8 KB | 33 KB reserved | 43k | 22k |
| jsony | 25.2 KB | heap | 77k | 14k |

## Licences

`proof/pacifica.nim`, `proof/fxmath.nim` and `main/ref_pacifica.cpp` derive from WLED and are
EUPL-1.2. `errors/results.nim` is arnetheduck/nim-results 6f4e4b0, MIT, see
`errors/results-LICENSE-MIT`.
