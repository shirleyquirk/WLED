# LED test rig

Turns a Raspberry Pi Pico W into a rig that lets a person or an AI agent work on real
ESP32 boards: flash a build, read the log, restart a board, and time the signal on an
LED wire. It speaks MCP.

    Claude -- HTTPS --> relay (Cloudflare Worker) <-- WebSocket, opened by the rig -- Pico W -- wires --> test boards

The rig listens on nothing, so no port is opened at home. It has four fixed actions
and no way to send it a command:

| Action | What it does |
|---|---|
| `list_boards` | The five places for a board, and which have a powered board in them |
| `flash` | Downloads a build from one of this repository's [releases](https://github.com/shirleyquirk/WLED/releases), checks its SHA-256 and chip, writes it and verifies it |
| `serial` | Reads a board's log; can restart the board and send it text first |
| `capture_leds` | Times and decodes the WS28xx signal: frames, lights, colours |

This branch has a history of its own and shares no code with WLED.

**This repository is public.** No keys, passwords, addresses or network names here.
The rig keeps its settings in its own flash.

## Wiring

Start with one classic ESP32 in place 0 and add the others later. The numbers are the
Pico's GP names, not its pin positions.

| Place | to the board's RX | to its TX | to its EN | to its boot pin |
|---|---|---|---|---|
| 0 | GP0 | GP1 | GP2 | GP3 |
| 1 | GP4 | GP5 | GP6 | GP7 |
| 2 | GP8 | GP9 | GP10 | GP11 |
| 3 | GP12 | GP13 | GP14 | GP15 |
| 4 | GP16 | GP17 | GP18 | GP19 |

| Chip | RX | TX | Boot pin |
|---|---|---|---|
| ESP32 | GPIO3 | GPIO1 | GPIO0 |
| ESP32-S3 | GPIO44 | GPIO43 | GPIO0 |
| ESP32-C3 | GPIO20 | GPIO21 | GPIO9 |

- Join a GND pin of every board to a GND pin of the Pico.
- Power each board as usual, from its own USB socket or 5 V pin.
- LED inputs are GP20, GP21 and GP22. Connect one straight to the ESP32's data pin.
  **3.3 V only:** never to the 5 V side of a level shifter or to a powered LED strip.
- A board's own USB chip also drives its RX pin, and on some boards it wins. If `flash`
  says the board does not answer but `serial` shows its log, that is the likely reason.

## Setting up the relay and the rig

The Pico is set up over USB, which needs a computer for about ten minutes. The rest
works from a phone.

1. Hold the Pico's BOOTSEL button while plugging it in. It appears as a drive. Copy
   [rig.uf2](https://github.com/shirleyquirk/WLED/releases/download/rig-v1/rig.uf2) to it.
2. Open its console: `screen /dev/tty.usbmodem*` on a Mac, `screen /dev/ttyACM0` on Linux,
   or PuTTY on its COM port on Windows. Press Enter for the list of commands.
3. Type `wifi` and answer the two questions. The Pico W only does 2.4 GHz. Use a guest
   network if you have one.
4. Type `keys`. It shows Claude's key, once, and two hashes. Put the key in your password
   manager. Don't put it in a chat, a document or a repository.
5. Make a free Cloudflare account for this alone, with two-factor sign-in. Open
   [this page](https://deploy.workers.cloudflare.com/?url=https://github.com/shirleyquirk/WLED/tree/nim-rig/relay).
   It copies `relay/` into a new repository of yours and publishes it. When it asks for
   GitHub access, choose only the new repository if it lets you. When it asks for the two
   settings, paste the two hashes.
6. Type `relay rig.SOMETHING.workers.dev`, with the address Cloudflare gave. `status`
   should soon say `WiFi connected, keys made, relay connected`. The Pico can now run
   from any USB charger.
7. In Claude, Settings > Connectors, add a custom connector. The address is
   `https://rig.SOMETHING.workers.dev/mcp`. For sign-in choose the key, sent as
   `Authorization: Bearer`, and paste Claude's key.

Publishing runs Cloudflare's `wrangler`, an npm program, on Cloudflare's computers. It can
reach that Cloudflare account and the new repository, and nothing at home.

## Security

- **Two keys, one job each.** Claude's key lets Claude ask for actions. The rig's key lets
  the rig answer. Neither opens the other's door. The relay keeps only their hashes, and
  the rig checks Claude's key again itself.
- **Cloudflare can read the traffic**, Claude's key included, because HTTPS ends there.
  What that key can do is the four actions, on test boards.
- **Strangers get an empty 401.** Enough of them could use up the day's free requests
  (100,000), and the rig is then out of reach until midnight UTC.
- **The rig checks who it talks to**, against the authorities in `pico/board/roots.pem`.
  It has no clock, so it doesn't notice an expired certificate.
- **Whoever holds the Pico can read its flash**, which has the WiFi password and the rig's
  key, though not Claude's.
- **Boards can lie.** Treat their logs as data.
- Anyone who can push to this repository or change its releases can choose what runs on
  the test boards. Keep
  the boards off your home WiFi.

If a key leaks or the Pico is lost: `keys` makes new ones. Put the hashes in the Worker's
settings and the new key in the connector.

## The code

| | |
|---|---|
| `relay/` | The Worker |
| `pico/src/` | The rig, in Nim, with nothing from Nim's package manager. `hal.h` is all it needs from the machine |
| `pico/board/` | The Pico W underneath it: WiFi, TLS, pins, and the program that times LED pulses |
| `pico/build.sh` | Builds `rig.uf2` with Raspberry Pi's pico-sdk 2.3.1 |
| `json/` | The JSON library the rig uses: one file, `pull.nim`, and its tests |
| `esp32/` | Nim test firmwares for the ESP32, one of which the rig's tests flash. See its [README](esp32/README.md) |

Nothing built is in git. Each push to this branch makes GitHub Actions
(`.github/workflows/rig.yml`) build everything and run every test, and keep what it built
for 90 days as the run's `files`. Pushing a tag such as `rig-v2` does the same and then
adds the files to a release of that name, which stays. Making the release on GitHub's page,
with a new tag on `nim-rig`, works too. The rig can only flash from releases. [HANDOFF.md](HANDOFF.md) says where the
work stands.

`pico/tests/e2e.py` sends real requests through the real Worker, on Cloudflare's own
runtime, to the rig's own code built for a computer. That flashes Espressif's emulated
ESP32 through the chip's own loader, starts it and reads its log. `capture_sim.py` runs
the pulse timing program on a made-up signal. `tls.sh` checks that the rig's TLS settings
refuse the wrong servers.

**Not tested yet:** `pico/board/hal_pico.c` on a real Pico W, any real board (including
flashing at the fast speed, which the emulator can't do), Cloudflare's publishing page,
and Claude's connector.
