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

### On real lights, with WLED

    nim build.nims
    nim c -d:release -r serve.nim           # then open http://localhost:8080
    nim c -d:release -r serve.nim --lan     # let phones on your network open it too

Pick "Christmas tree", press "Find it", then "Broadcast". Web pages can't send
UDP, so `serve.nim` passes each frame on. With `--lan`, anyone on your network
can control the lights. To match your own tree, use the sliders and "Line up the lights", and change `Lights`,
`StringLength` and `TreeHeight` in `web.nim`.

Built with Nim 1.6.14. `build.nims` also needs Node, to check that the native
and JavaScript builds dream identical frames.

## Read it

| File | What it is |
|---|---|
| `dreambox.nim` | The whole algorithm. Imports nothing, does no I/O. Start here. |
| `dither.nim` | Bayer, noise, golden ratio, Floyd–Steinberg, Atkinson, along the string, over time |
| `tree.nim` | A string of lights wound round a cone: who is next to whom |
| `palette.nim` | Palettes as curves through colour space, and which points to pick |
| `temper.nim` | Temper colours, from the interference of light in oxide on steel |
| `scenes.nim` | A synthetic fire and sea to watch |
| `terminal.nim`, `web.nim`, `page.html` | The two front ends |
| `wled.nim`, `serve.nim` | Finding WLED controllers, and the bridge from the page to them |
| `same.nim` | Prints 16 checksums. A port that prints the same 16 is right. |

## Known gaps

- It knows texture but not place, beyond a 4×4 grid, so flames float.
- Each pixel sees only its neighbours, so big shapes hold together less well
  at high resolution.
- Auto-contrast and colour learning for video clips live in `web.nim`. They
  need to move out before a hardware port.
- One box can run only one dream at a time.
- For hardware, the dice and the thermostat need a fixed-point format.
