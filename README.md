# dreambox

It watches a video, counts what each pixel does given its surroundings, then
pulls the cable and keeps going by itself, rolling weighted dice from the
counts. Fire, water, smoke and leaves suit it. Faces don't.

There is no neural network: just a table of counts, a shift register for luck,
and a thermostat that stops the fire eating the screen.

## Run it

    nim c -d:release -r terminal.nim                  # in a terminal
    nim c -d:release -r terminal.nim sea 48 floyd 4   # scene, width, dither, shades
    nim build.nims                                    # writes index.html

Built with Nim 1.6.14. `build.nims` also needs Node, to check that the native
and JavaScript builds dream identical frames.

## Read it

| File | What it is |
|---|---|
| `dreambox.nim` | The whole algorithm. Imports nothing, does no I/O. Start here. |
| `dither.nim` | Bayer, noise, Floyd–Steinberg, Atkinson |
| `palette.nim` | Palettes as curves through colour space, and which points to pick |
| `temper.nim` | Temper colours, from the interference of light in oxide on steel |
| `scenes.nim` | A synthetic fire and sea to watch |
| `terminal.nim`, `web.nim`, `page.html` | The two front ends |
| `same.nim` | Prints five checksums. A port that prints the same five is right. |

## Known gaps

- It knows texture but not place, beyond a 4×4 grid, so flames float.
- Each pixel sees only its neighbours, so big shapes hold together less well
  at high resolution.
- Auto-contrast and colour learning for video clips live in `web.nim`. They
  need to move out before a hardware port.
- One box can run only one dream at a time.
- For hardware, the dice and the thermostat need a fixed-point format.
