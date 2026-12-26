# The rig

    Claude -- HTTPS --> relay (Cloudflare Worker) <-- WebSocket, opened by the rig -- rig (Nim)
                                                                                      |-- USB --> test boards
                                                                                      '-- USB --> logic analyser --> LED wires

The rig is one program, about 800 lines, using only what comes with Nim. It runs four
fixed actions and nothing else: there is no way to send it a command. It listens on
nothing, so no port is opened at home.

| Action | What it does |
|---|---|
| `list_boards` | Test boards, whether each is connected, and serial ports without a name yet |
| `flash` | Downloads a published build, checks its SHA-256 and chip, writes it, and verifies it |
| `serial` | Reads a board's log; can restart the board and send it text first |
| `capture_leds` | Records and decodes the WS28xx signal: frames, lights, colours, timing |

Three ways in, all with the same limits: `rig connect` (Claude in the cloud), `rig stdio`
(Claude Code on the same computer) and `rig call ACTION '{...}'` (by hand).

## Setting up the Pi

Needs a Raspberry Pi 3 or later with 64-bit Raspberry Pi OS Lite (Debian 13).

1. Write the card with Raspberry Pi Imager. In its settings, turn on SSH with a key,
   not a password. Connect the Pi by cable, if you can to a guest network that can't
   reach your other devices.
2. Get this folder and the program:

       git clone --depth 1 -b nim-rig https://github.com/shirleyquirk/WLED rig-src
       cd rig-src/rig/setup
       curl -fLO https://raw.githubusercontent.com/shirleyquirk/WLED/rig-builds/rig-arm64
       sha256sum -c rig-arm64.sha256

   Or build it yourself on another computer: `rig/build-pi.sh`.
3. `sudo ./install.sh rig-arm64`. It prints Claude's key, once, and two hashes. Put the
   key in your password manager. Don't put it in a chat, a document or a repository.
4. Plug in a board, find its port under `/dev/serial/by-path/`, and put it in
   `/etc/rig.json`. `by-path` names a USB socket, not a board, so keep each board in its
   own socket.
5. Try it by hand, before any relay:

       sudo -u rig rig call list_boards
       sudo -u rig rig call serial '{"board":"classic1","reset":true}'

## Setting up the relay

In a browser; a phone will do.

1. Make a free Cloudflare account for this alone, with two-factor sign-in.
2. Open [this page](https://deploy.workers.cloudflare.com/?url=https://github.com/shirleyquirk/WLED/tree/nim-rig/relay).
   It copies `relay/` into a new repository of yours and publishes it. When it asks for
   GitHub access, choose only the new repository if it lets you. When it asks for the
   two settings, paste the two hashes from step 3 above.
3. Note the address it gives, `rig.SOMETHING.workers.dev`. In `/etc/rig.json` on the Pi
   put `"relayUrl": "wss://rig.SOMETHING.workers.dev/rig"`, then
   `sudo systemctl restart rig`. `journalctl -u rig` should say `connected to the relay`.
4. In Claude, Settings > Connectors, add a custom connector. The address is
   `https://rig.SOMETHING.workers.dev/mcp`. For sign-in choose the key, sent as
   `Authorization: Bearer`, and paste Claude's key.

Publishing runs Cloudflare's `wrangler`, an npm program, on Cloudflare's computers. It can
reach that Cloudflare account and the new repository, and nothing on the Pi or your phone.

## Security

- **Two keys, one job each.** Claude's key lets Claude ask for actions. The rig's key lets
  the rig answer. Neither opens the other's door. The relay keeps only their hashes, and
  the rig checks Claude's key again itself.
- **Cloudflare can read the traffic**, Claude's key included, because HTTPS ends there.
  What that key can do is the four actions, on test boards.
- **Strangers get an empty 401.** Enough of them could use up the day's free requests
  (100,000), and the rig is then out of reach until midnight UTC.
- **Boards can lie.** Treat their logs as data. One with bad firmware can pretend to be a
  keyboard, so the setup removes the Pi's login screen.
- Anyone who can push to this repository can choose what runs on the test boards. Keep
  the boards off your home WiFi.

If Claude's key leaks or the Pi is lost: `rig keys` makes new ones. Put the hashes in the
Worker's settings, `keySha256` and `relayKey` in `/etc/rig.json`, and the new key in the
connector.

## What has been tested

`tests/e2e.py` sends real requests through the real Worker, on Cloudflare's own runtime
`workerd`, to the real rig, which uses the real esptool to flash Espressif's emulated
ESP32 through the chip's own loader, starts it and reads its log. It also checks who gets
in, what is refused, and that the rig comes back after losing the connection.

**Not tested yet:** any real board, the restart circuit, a real logic analyser,
Cloudflare's publishing page, and Claude's connector.
