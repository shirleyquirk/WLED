# Animation framework, a prototype

A way to build LED animations as patches: layers of pictures, processed by stages, then looked at by
each light. It's an experiment to settle the design, not firmware. Nothing in WLED uses it. Where it
stands, and what isn't agreed, is in [HANDOFF.md](HANDOFF.md).

Needs Nim 2.4.4 and Python 3, and no Nim packages. The page test also needs Node 22 and Chrome.

    nim build.nims            # the preview: makes page/tree.js, then open page/index.html
    nim test.nims             # the checks that need only a computer
    node test/test_page.js    # works every control of the built page

To count instructions on an emulated ESP32 (x86-64 Linux, Python 3.13, CMake and Ninja; QEMU needs
`libslirp0` and `libpixman-1-0`):

    bench/get-tools.sh        # once: pinned compiler, ESP-IDF, emulator and Nim, into bench/tools
    bench/run.sh              # or bench/run.sh <a Nim file of your own>

| File | What it is |
|---|---|
| `core.nim` | What an effect can use: time, positions, maths, colour |
| `effects.nim` | Six effects. Only Fire keeps a state |
| `show.nim` | Clocks, fixed steps, and the last stage: brightness, rounding and what it owes |
| `hooks.nim` | Sliders, and the LFOs and inputs that move them |
| `pipeline.nim` | The canvas, the stages, and where each light looks |
| `patch.nim` | Layers, how they meet, and the player |
| `patches.nim` | Seven patches to start from |
| `tree.nim` | Reads the surveyed tree from Dreambox's folder |
| `webpatch.nim`, `page/index.html`, `fastcopy.py` | The preview: its engine, its page, and a speed-up for Nim's JavaScript |
| `loops.nim` | Records effects as GIFs for stock WLED 16's Image effect |
| `count-effects.py` | How WLED's own effects keep time and state |

Generated files (`page/tree.js`, `gifs/`, `out/`, `bench/build/`, `bench/tools/`) aren't committed.
