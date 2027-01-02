# Effects as a graph: a sketch

Asked for by Benjamin, 29 December 2026. **Not agreed, and not for merging.** It tests whether a graph with a few kinds
of wire can say two things: a circle for every pixel of a small dithered picture, and one circle bouncing on a Lissajous
path with a trail, like reverb. It can. `Patches.hs` has both.

`make` works them out the slow, plain way and draws a GIF of each, on the first tree's lights seen from above. It needs
`ghc` 9.2 or later (with its `containers`, `mtl`, `bytestring` and `text`) and Python with Pillow.

**To write one,** change `mine` in `Guide.hs` and run `make picture of=mine`. That makes `build/mine.gif`.

| File | What |
|---|---|
| `Guide.hs` | **Start here to write patches.** Small examples, one idea each |
| `Patches.hs` | The two patches above, and two more for the checks |
| `Patch.hs` | The language: every node, and how a patch becomes a graph |
| `Region.hs` | Paths, and the regions that strokes and fills cover. It turns them into sums |
| `Graph.hs` | The graph: numbered nodes, and the sums between them |
| `Meaning.hs` | What a graph looks like, and how much work it is |
| `Format.hs`, `format.md` | The graph as bytes, for sending to a board: the code, and what each byte means |
| `Sent.hs` | Checks the format on every patch in `Guide.hs`: `make sent`. `make sent of=spots` lists one |
| `player.nim` | Plays those bytes, on a board or a computer |
| `playertest.nim` | Checks the player against `Meaning.hs` and `Format.hs`: `make player`, with Nim 2 or later |
| `playerbench.nim` | Plays every patch on an emulated ESP32 and counts the cost: `animation/bench/run.sh graph/playerbench.nim`, after `make player` and `animation/bench/get-tools.sh` |
| `page/` | The patch editor, for a browser: see below |
| `Draw.hs`, `draw.py` | Turn patches into pictures |
| `Count.hs` | Checks that looking only at nearby circles changes nothing, and counts the work. `make check` runs it |
| `dots.nim` | One layer of dots, several ways, counted on an emulated ESP32: `animation/bench/run.sh graph/dots.nim`, after `animation/bench/get-tools.sh` |
| `spirals.nim` | Spirals as straight pieces or as arcs, counted on an emulated ESP32: `animation/bench/run.sh graph/spirals.nim`, after `make build/lights.txt` |
| `join-points.py` | How much work it is to find a curve between two points, given its heading at each |
| `aesthetic.py` | Finds the curve between two points whose bend follows a formula, given the heading at each end, or the heading and curvature |
| `aesthetic_check.py` | How much work that is, and how close it gets |
| `branch_look.py`, `branch-look.html` | One tree drawn with three rules for how a branch follows its parent, and a page to compare them. The command is at the top of the first |
| `lanes.c` | Whether four lights at a time is quicker than one. The command is at the top of the file |

## The idea

- **Each line of a patch is a node, and its name is the wire.** So text and graph say the same thing.
- **Wires have kinds:** numbers, grids (so many cells by so many), shapes (no pixels), and lights. Joining the wrong two
  is a type error. Hits (notes, beats) should be a fifth: not written.
- **One or many.** `position`, `bright` and `colour` give a number for each cell of a grid. Put one into `circle` and you
  get a circle for each cell, so nothing needs repeating. Two grids of different sizes in one node is an error, but only
  when it runs: the types don't catch it.
- **A shape needn't become pixels.** `draw` makes it a grid. `look` works it out just where the lights are.
- **A mapping is the point each light looks at:** two numbers for each light.
- **`loop` is the only way round in a circle,** and it goes through a memory that holds the last tick.

## The patch editor

`page/build.py` makes `page/build/index.html`: one 3.5 MB file with the text, a slider for each knob, and the tree.

    page/get-microhs.sh          # once
    python3 page/build.py
    make player                  # makes what the test compares with
    node page/test.js

- **The text is compiled in the page,** by MicroHs 0.18.6. Patches come out the same size as with GHC, except that the ones with a curve are 2 bytes longer. The reason
  isn't known. An edit
  takes about 2 seconds in Chromium on a computer. The language is compiled beforehand; only the patch is compiled there.
- **The lights come from `player.nim`,** the code for the board, built for WebAssembly. `page/libc` has the few C functions
  it needs.
- **`page/lib` stands in for `containers` and `mtl`,** which MicroHs doesn't come with. It has only what we use.
- **A `HasField` instance is written differently for MicroHs:** `getField` takes the field's name first. `build.py` rewrites ours.
  One typed into the page needs `getField _ (…)`.
- MicroHs's web version is the ready-built one in its repository. It isn't rebuilt here, as that needs Emscripten.

It hasn't been opened on a phone, or in Safari.

## On an emulated ESP32

`playerbench.nim` colours all 812 lights from each patch's bytes. Every light is within half a step of 255 of `Meaning.hs`, for
the first three ticks. Instructions are in thousands. At 25 frames a second one core has about 3,800, if an instruction
takes 2.5 cycles, which is a guess.

| Patch | A frame | A frame with no runtime checks | Memory, KB |
|---|---|---|---|
| `oneDot` | 378 | 243 | 31 |
| `ball` | 580 | 403 | 97 |
| `spots` | 1,272 | 901 | 39 |
| `blurred` | 1,858 | 1,200 | 57 |
| `flowers` | 2,206 | 1,478 | 44 |
| `hill` | 686 | | 39 |
| `snake` | 705 | | 40 |
| `sweep` | 967 | | 38 |
| `runner` | 365 | | 44 |
| `rings` | 594 | | 33 |
| `holes` | 1,020 | | 36 |
| `glass` | 2,630 | | 66 |
| `curves` | 16,407 | | 104 |

`curves` has a bezier for each of 9 cells, and is four times too slow. A curve for each cell needs a stroke of its own on the
board. One curve on its own is a row of 16 stamps, each a short line.

Runtime checks are on. The emulator counts instructions, not time, and nothing here has run on a real board.

## Spirals: straight pieces or arcs

`spirals.nim` draws two spirals that have no formula for a place, only for which way they head at each length. Thousands of
instructions a frame for 812 lights, walking along the curve and finding the nearest place on it for each light near it.
Blending and colour aren't included. The stroke is 0.1 wide with a feather of 0.03, and "off" is against 1,024 straight pieces.

| Pieces | Cornu, 4 turns | Worst light off, of 255 | Log, 3 turns | Worst light off, of 255 |
|---|---|---|---|---|
| 64 straight | 173 | 46 | 278 | 20 |
| 128 straight | 304 | 12 | 533 | 4 |
| 256 straight | 577 | 3 | 1,038 | 1 |
| 32 arcs | 129 | 28 | 147 | 12 |
| 48 arcs | 153 | 13 | 195 | 4 |
| 64 arcs | 184 | 7 | 246 | 2 |

## Written so that it can be fast

A node never hands your code the whole picture unless you ask for it. What it hands over is all your code can use, so the
compiler knows how far it looks without having to read it.

| Node | What your function gets | So the compiler knows |
|---|---|---|
| `fill` | One cell | It needs that cell only |
| `nearby` | That cell and those within its reach | How many cells away |
| `stamp` | A place inside the shape, 0 in the middle and 1 at the edge | Nothing shows beyond the size you gave |
| `diffuse`, `loop` | The whole grid | It has to be worked out and kept |

`flowers` in `Patches.hs` uses the middle two with functions of its own.

## Only what the lights need

`look` works backwards. For each light it finds the few stamps that could reach it, and never draws a canvas. A middle that
comes from `position` is on the grid, so the nearby ones follow from the light's place. Every sum knows its lowest and
highest answer as well as its exact one, so the biggest stamp is known from the formula for the size. With knobs anywhere in
their range, that gives the worst case before a patch runs.

Without those two it tries every stamp: right, but slow. `make check` compares both ways exactly, on 812 lights. A spread
of 1 is a circle that just touches the next, for a cell at full brightness.

| Cells | Spread | Circles tried, all | Only near | A light | Cells asked for |
|---|---|---|---|---|---|
| 12 x 12 | 1 | 116,928 | 815 | 1 | 93 of 144 |
| 12 x 12 | 2 | 116,928 | 3,240 | 4 | 122 of 144 |
| 12 x 12 | 5 | 116,928 | 19,224 | 24 | 144 of 144 |
| 48 x 48 | 2 | 1,870,848 | 3,248 | 4 | 955 of 2,304 |

`diffuse` and `loop` need whole grids, as each cell depends on others that no light asked for.

## On an emulated ESP32

Thousands of instructions a frame for 812 lights, everything included: the picture, the circles, and the blending. Nim's
checks are off. At 25 frames a second one core has roughly 3,800, if an instruction takes 2.5 cycles, which is a guess.

**12 x 12 circles, opaque, later ones on top**

| Way | Spread 1 | 2 | 3 | 5 | One huge | All huge |
|---|---|---|---|---|---|---|
| Try every circle | 2,135 | 2,296 | 2,551 | 3,328 | 2,211 | 12,644 |
| Draw on a 48 x 48 canvas, then read | 479 | 1,166 | 2,163 | 5,020 |  |  |
| Each light looks nearby | 242 | 480 | 842 | 1,910 | 3,689 | 13,205 |
| The same, top circle first, stopping when nothing below shows | 224 | 319 | 372 | 513 | 2,160 | 482 |
| Each circle finds its lights | 213 | 418 | 740 | 1,698 | 298 | 12,361 |
| The same, top circle first, stopping when nothing below shows | 202 | 272 | 334 | 495 | 228 | 569 |

**48 x 48 circles**

| Way | Spread 1 | 2 | 3 | 5 |
|---|---|---|---|---|
| Each light looks nearby | 333 | 678 | 1,124 | 2,374 |
| The same, top circle first, stopping when nothing below shows | 316 | 473 | 567 | 821 |
| Each circle finds its lights | 1,030 | 1,404 | 1,663 | 2,810 |
| The same, top circle first, stopping when nothing below shows | 1,130 | 1,346 | 1,335 | 1,618 |

Every way but the canvas gives the same colours, to within half a step of 255. The canvas is coarser. "Looks nearby" works
out a circle when first asked, and keeps it.

- **Start from whichever there are fewer of.** With 144 circles and 812 lights, circles should look for lights. With 2,304
  circles, lights should look for circles.
- **Circles that look for their lights need no limits.** Each uses its own size, and may sit anywhere. The lights are put in
  boxes once a frame, after the mapping has moved them.
- **Stopping early is what tames overlap,** but only for opaque circles. If they're see-through or add up, everything
  shows, and huge ones cost as much as trying them all.

## Several at a time

Overlaps have to be laid in order, so circles can't share a vector. Lights can: one circle on several lights at once. Circles
that look for their lights already work that way, on runs of about 9 to 23 lights. On a PC, four at a time takes 1.27 ns a
light against 2.73 for runs of 8, and 1.01 against 2.43 for runs of 16 (`lanes.c`).

## Inputs by name or position

A node takes its inputs either way: `circle { at = p, size = 0.2, colour = c }` or `circle p 0.2 c`. By name, they go in any
order and the rest have defaults. A dot reads part of a value: `picture.colour`.

- **A name that belongs to another node** compiles, and fails when the patch is built: `circle { levels = 2 }`.
- **A missing input with no default,** such as `diffuse`'s grid, also fails then, and says which.

## Not here

Hits, sending a patch or a knob's place from the page to a board, and a real board. `Meaning.hs` tries every stamp that doesn't sit on a grid; the player doesn't.
