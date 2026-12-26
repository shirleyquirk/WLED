# LED test rig

A small program for a Raspberry Pi that lets a person or an AI agent work on real
ESP32 boards: flash a build, read the log, restart a board, and capture the signal
on the LED wires. It speaks MCP, and Claude reaches it through a small Cloudflare
Worker in `relay/`. See [rig/README.md](rig/README.md).

This branch has a history of its own and shares no code with WLED.

**This repository is public.** No keys, passwords, addresses or network names here.
The rig's settings live in `/etc/rig.json` on the Pi.
