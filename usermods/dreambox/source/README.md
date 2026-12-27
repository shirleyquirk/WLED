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

No computer needed: put the page on the controller.

1. `nim build.nims`, and rename `index.html` to `dreambox.htm`.
2. Open `http://<your WLED>/edit` and upload it.
3. Open `http://<your WLED>/dreambox.htm` and press "Broadcast".

It streams at full speed on WLED 16 or later, and slowly on 0.14 and 0.15.
The page does the dreaming, so keep it open and in front. It is only a file on
the controller: uploading a new one never touches WLED's own settings.

Or serve it from a computer, which finds WLED by itself and uses UDP:

    nim c -d:release -r serve.nim           # then open http://localhost:8080
    nim c -d:release -r serve.nim --lan     # let phones on your network open it too

With `--lan`, anyone on your network can control the lights.

`NOTES.md` is what we learned the hard way.

To match your own tree, use "Where the lights are" on the page: it finds every
light from a phone video. `Lights`, `Strings` and `StringLength` are in `web.nim`.

The page goes by, in this order: a map measured in that browser; `tree-map.txt` on
the controller, if there is one; and the one built in, `trees/first/tree-map.txt`.

`tree-layout.json` has the same places in centimetres, for anything else to use.

Needs Nim 1.6 or later. `build.nims` also needs Node, to check that the native
and JavaScript builds dream identical frames.

## Read it

| File | What it is |
|---|---|
| `dreambox.nim` | The whole algorithm. Imports nothing, does no I/O. Start here. |
| `dither.nim` | Bayer, noise, golden ratio, Floyd–Steinberg, Atkinson, along the string, over time |
| `lay.nim` | Lights in any places round a tree: who is next to whom, and laying a picture on them |
| `tree.nim` | An even spiral, to go by until the real tree is measured |
| `blink.nim` | Every light blinks its number; finds them all in a video of that |
| `survey.nim` | From dots in a video to places on the tree, the unseen back included |
| `recover.nim` | The same from the command line, with pictures to check it by |
| `surveyed.nim` | Checks that the first real tree still comes out right |
| `trees/` | That tree: its lights as seen, its layout. And pretend trees to test on |
| `palette.nim` | Palettes as curves through colour space, and which points to pick |
| `temper.nim` | Temper colours, from the interference of light in oxide on steel |
| `scenes.nim` | A synthetic fire and sea to watch |
| `terminal.nim`, `web.nim`, `page.html` | The two front ends |
| `footage.nim` | Opens a video or GIF, and keeps it playing whatever the phone does |
| `browser.nim` | The few bits of the browser, and of WLED's web interface, that the page needs |
| `packets.nim` | The three ways WLED takes pixels |
| `wled.nim`, `serve.nim` | Finding WLED controllers, and the bridge from the page to them |
| `seed.nim` | Squeezes a dream from 9 MB to a file of a few tens of KB |
| `gif.nim`, `lzw.nim` | Packs a recording into a GIF, and reads it back in very little memory |
| `tape.nim` | Record anything, get back a GIF that WLED 16 repeats by itself, on stock firmware |
| `giffile.nim` | Reads anybody's GIF, for something to watch |
| `player.nim` | Dreams from that file |
| `stage.nim` | The whole show with nobody watching: clip, dream, dither, colours. The page's preview and the controller both run this. |
| `controller.nim` | The stage as C, for the WLED add-on: `nimble build`, in the folder above |
| `frames.nim` | Writes frames to check that C against |
| `same.nim` | Prints 41 checksums. A port that prints the same 41 is right. |

## Known gaps

- It knows texture but not place, beyond a 4×4 grid, so flames float.
- Each pixel sees only its neighbours, so big shapes hold together less well
  at high resolution.
- Auto-contrast and colour learning for video clips live in `web.nim`. They
  need to move out before a hardware port.
- For hardware, the dice and the thermostat need a fixed-point format.
