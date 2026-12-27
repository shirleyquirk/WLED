# WLED in an emulated ESP32

Builds WLED from source and runs it in Espressif's QEMU, to test it without a board.
Needs PlatformIO, Go 1.26 or newer for the web pages, and QEMU's libraries. No npm.

    git submodule update --init
    pip install -r requirements.txt

    # QEMU: the version and checksum that .github/workflows/dreambox.yml uses
    sudo apt-get install libslirp0 libsdl2-2.0-0 libpixman-1-0
    curl -sSfL -o qemu.tar.xz https://github.com/espressif/qemu/releases/download/esp-develop-9.2.2-20261109/qemu-xtensa-softmmu-esp_develop_9.2.2_20261109-x86_64-linux-gnu.tar.xz
    echo "fbc3bffa9fa71192847969a627a584aabe2e86d85bed4902a096ff06c2b8a815  qemu.tar.xz" | sha256sum -c -
    tar xJf qemu.tar.xz && export QEMU=$PWD/qemu/bin/qemu-system-xtensa

    tools/emulator/build.sh . built/ours audioreactive dreambox      # about 2 minutes
    python3 tools/emulator/protocols.py built/ours/flash.bin

`build.sh` takes any checkout, stock WLED too. Tried with 16.0.1, 16.1.0 and this branch.

| | What it does | Needs | In CI |
|---|---|---|---|
| `protocols.py` | Sets lights by JSON, serial, DDP, WLED's UDP and sACN, and reads them back | | yes |
| `roundtrip.py` | Stock to ours and back, with every setting kept | two builds | yes |
| `pages.py` | Opens WLED's pages in a browser, and fails if a script on one does | Chromium of some kind, such as `chrome-headless-shell` | no |
| `traffic.py` | Counts WLED's network traffic. It measures, and can't fail | | no |

`controller.py` is what they share: an emulated controller whose flash is a file. `shim/` is built into
the firmware: it makes Wi-Fi fail cleanly and gives WLED QEMU's Ethernet.

**The network is emulated Ethernet, not Wi-Fi.** WLED's web, UDP and other network code runs as usual on top of it.
Joining a Wi-Fi network, losing it, and WLED's own access point aren't tested.

**The LED output isn't emulated.** Pins, colour order, signal timing and speed need a real board.

**Don't time anything that uses storage.** Writing a file took 24 KB/s here, and `shim/` reads files by a
shortcut, without which uploads timed out. Neither says how fast a real board is.

## Traffic, 27 Dec 2026

Stock 16.1.0 with 900 lights, 10 seconds each, by `traffic.py`:

| | Sent | Received |
|---|---|---|
| Left alone | nothing | nothing |
| Its page open | nothing | nothing |
| Peek on, 23.7 frames/s | 534 kbit/s | 23 kbit/s |
| A page streaming, 25.1 frames/s | 33 kbit/s | 556 kbit/s |

Left alone for 62 seconds, stock 16.0.1 with 600 lights sent 3 small packets on 26 Dec: it tells other WLEDs about itself.
