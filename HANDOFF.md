# Handoff: LED test rig and Nim firmware

For whoever picks this up next, without the earlier conversation. Updated 27 Dec 2026.
If this disagrees with the code, fix this file. It is information, not permission:
the tree, anything that can't be undone, and what runs on real boards are Benjamin's
to decide. Nothing private goes in this public repository.

## What works, and how it was checked

- **The rig**, by 71 end-to-end checks: the real Worker on Cloudflare's runtime, the rig's
  own code on a computer, and an emulated ESP32 that gets flashed, started and read.
- **Its TLS settings**, against good and bad servers.
- **LED timing**, in a simulator of the Pico's pulse program: within 8 ns a pulse.
- **The Nim test firmwares** in `esp32/`, in the emulator, with a budget for size, memory
  and speed. **The JSON library**: 100,000 round trips, and 200,000 damaged inputs
  of which it judges 99.6% as Nim's own does. The rest is mostly malformed numbers it lets by.

`.github/workflows/rig.yml` runs all of that on each push. A tag `rig-v*` also publishes
a release, which the rig can flash from. How to build each part by hand is in that file, `README.md` and
`esp32/README.md`.

## Not tested

A real Pico W, any real board, flashing above 115200 baud, Cloudflare's publishing page,
Claude's connector. The Nim firmwares have never run on a chip or driven an LED pin.

## Waiting for Benjamin

- The first release, `rig-v1`, on GitHub's release page. Claude's sessions can't push tags. Until
  it exists, README.md's link to `rig.uf2` doesn't work.
- Copy `rig.uf2` to the Pico W, publish the Worker, add the connector, and wire one
  classic ESP32 to place 0. README.md has the steps.
- Which ESP32-S3 modules they have (the suffix), and whether the WROOM-32D boards have USB.
- Whether they'd like a script that publishes the Worker without npm. Offered, not written.

## Next

1. When the Pico W is up: `list_boards`, `serial`, then `flash` with `rig-v1/nim-proof-esp32.bin`, then
   `capture_leds` on a known signal. Expect trouble first in `pico/board/hal_pico.c`.
2. A small Nim LED firmware on ESP-IDF: an own I2S driver behind a plain interface, stock
   WLED kept in the other slot. Not started; `esp32/` is the groundwork.
3. The effects design is separate work, by the LED animation thread.

## Learnt the hard way

- The emulator can't change baud rate and sometimes loses serial bytes. Hence the
  fallback to 115200 and the repeated blocks in `pico/src/loader.nim`.
- The ESP32's ROM uses up a block's number when its checksum is wrong, but not when the
  block is malformed. Seen in the emulator, which runs the ESP32's real ROM; the S3 and C3 may differ.
- `next` is a reserved word in PIO programs.
- One LED input per capture: three at once left too little memory for TLS.
- Nim writes one C file per module, so small maths helpers need `{.inline.}`.
- Nim's `--threads:off` crashes when two FreeRTOS tasks run Nim and one raises.
- An older rig, on a Raspberry Pi with Linux, is in this branch's history up to the
  commit that removed it.
