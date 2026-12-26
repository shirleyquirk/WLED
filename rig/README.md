# The rig

    Claude in the cloud -- HTTPS, key --> tunnel --> rig (Nim) --USB--> test boards
                                                              --USB--> logic analyser --> LED wires

One program, about 650 lines, using only Nim's standard library. It runs four fixed
actions and nothing else. There is no way to send it a command.

| Action | What it does |
|---|---|
| `list_boards` | Test boards, whether each is connected, and serial ports without a name yet |
| `flash` | Downloads a published build, checks its SHA-256 and chip, writes it, and verifies it |
| `serial` | Reads a board's log; can restart the board and send it text first |
| `capture_leds` | Records and decodes the WS28xx signal: frames, lights, colours, timing |

Three ways in, all with the same limits: `rig serve` (MCP over HTTP), `rig stdio`
(MCP for Claude Code on the same computer) and `rig call ACTION '{...}'` (by hand).

## What has been tested

`tests/e2e.py` runs the real server and the real esptool against Espressif's
emulated ESP32: it flashes a whole image through the chip's own loader, starts it
and reads its log. It also checks who gets in and what is refused.

**Not tested yet:** any real board, the restart circuit, a real logic analyser, the
tunnel, and Claude's connector. The LED decoder has only seen made-up signals.

## Setting up the Pi

Needs a Raspberry Pi 3 or later with 64-bit Raspberry Pi OS Lite (Debian 13).

1. Write the card with Raspberry Pi Imager. In its settings, turn on SSH with a key,
   not a password. Connect the Pi by cable to a guest network that can't reach your
   other devices, above all not the LED controller in use at home.
2. Get this folder and the program:

       git clone --depth 1 -b nim-rig https://github.com/shirleyquirk/WLED rig-src
       cd rig-src/rig/setup
       curl -fLO https://raw.githubusercontent.com/shirleyquirk/WLED/rig-builds/rig-arm64
       sha256sum -c rig-arm64.sha256

   Or build it yourself on another computer: `rig/build-pi.sh`.
3. `sudo ./install.sh rig-arm64`. It prints an access key once. Put it in your
   password manager. Don't put it in a chat, a document or a repository.
4. Plug in a board, find its port under `/dev/serial/by-path/`, and put it in
   `/etc/rig.json`. Then `sudo systemctl restart rig`.
5. Try it by hand, before any tunnel:

       sudo -u rig RIG_CONFIG=/etc/rig.json rig call list_boards
       sudo -u rig RIG_CONFIG=/etc/rig.json rig call serial '{"board":"classic1","reset":true}'

`by-path` names a USB socket, not a board, so keep each board in its own socket.

## The tunnel

Claude connects from Anthropic's cloud, so the rig needs a public HTTPS address.
Assessed 26 December 2026, from documentation and published advisories. The code
was not audited and nothing was installed.

| | Tailscale Funnel | Cloudflare Tunnel |
|---|---|---|
| Who can read the traffic, key included | Nobody between: HTTPS ends on the Pi | Cloudflare: HTTPS ends on their servers |
| Needs | A Tailscale account | An account, and a domain of your own |
| Open source client | Yes | Yes |
| Other risk | Also makes a private network between your devices | Only carries what you point it at |

**Use Tailscale Funnel**, because the key stays private and no domain is needed.
It had 19 security bulletins in 2026. Several of the serious ones were in its SSH
feature, and one (TS-2026-008) let a single bad request to Funnel tie up a processor
core. All list a fixed version. So:

- version 1.106.3 or later, with automatic updates on
- never turn on Tailscale SSH, subnet routes, exit node or the web interface
- give the Pi an account or tailnet of its own, with no other devices in it
- Funnel only to `http://127.0.0.1:8765`

Funnel is still in beta. Its address appears in public certificate logs, so
strangers will find it. Without the key they get an empty 401 and nothing else.

## If something is lost

| Lost | Do |
|---|---|
| Access key | `rig key`, put the new hash in `/etc/rig.json`, restart, update the connector |
| The Pi | Remove it from Tailscale and delete the connector. It holds no GitHub key and no home WiFi password |

Anyone who can push to this repository can choose what runs on the test boards.
That is what the rig is for, and it should stop there: keep them off your home WiFi.
