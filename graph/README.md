# Effects as a graph: a sketch

Asked for by Benjamin, 29 December 2026. **Not agreed, and not for merging.** It tests whether a graph with a few kinds
of wire can say two things: a circle for every pixel of a small dithered picture, and one circle bouncing on a Lissajous
path with a trail, like reverb. It can. `Patches.hs` has both.

`make` works them out the slow, plain way and draws a GIF of each, on the first tree's lights seen from above. It needs
`ghc` (with its `containers` and `mtl`) and Python with Pillow.

| File | What |
|---|---|
| `Patches.hs` | **Start here.** The two patches |
| `Graph.hs` | The wires, the nodes, and what they mean |
| `Draw.hs`, `draw.py` | Turn them into pictures |
| `dots.nim` | One layer of dots, five ways, counted on an emulated ESP32: `animation/bench/run.sh graph/dots.nim`, after `animation/bench/get-tools.sh` |
| `Count.hs` | Checks that looking only at nearby circles changes nothing, and counts the work. `make check` runs it |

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

## Only what the lights need

`look` works backwards. For each light it finds the few circles that could reach it, and never draws a canvas. That needs
three things from `circle`, and nothing else from whoever writes the patch:

- **Where circles sit.** Centres that come from `position` are on the grid, so the nearby ones follow from the light's place.
- **How far one can reach.** Every sum knows its lowest and highest answer as well as its exact one, so the widest circle is
  known from the formula for the radius. With knobs anywhere in their range, that gives the worst case before a patch runs.
- **What overlap means.** `Brightest` or `OnTop`. Nearby circles are visited in the order they'd be drawn, so `OnTop` is right too.

Without the first two it tries every circle: right, but slow. `make check` compares both ways exactly, on 812 lights.
A spread of 1 is a circle that just touches the next, for a cell at full brightness.

| Cells | Spread | Circles tried, all | Only near | A light | Cells asked for |
|---|---|---|---|---|---|
| 12 x 12 | 1 | 116,928 | 815 | 1 | 93 of 144 |
| 12 x 12 | 2 | 116,928 | 3,240 | 4 | 122 of 144 |
| 12 x 12 | 5 | 116,928 | 19,224 | 24 | 144 of 144 |
| 48 x 48 | 2 | 1,870,848 | 3,248 | 4 | 955 of 2,304 |

`diffuse` and `loop` need whole grids, as each cell depends on others that no light asked for.

## On an emulated ESP32

Thousands of instructions a frame for 812 lights, everything included: the picture, the circles, and the blending. Nim's
checks are off; with them on, the cheapest way takes 9 to 11% more. At 25 frames a second one core has roughly 3,800, if an instruction takes 2.5 cycles, which is a guess.

| 12 x 12 circles | Spread 1 | 2 | 3 | 5 |
|---|---|---|---|---|
| Try every circle | 3,788 | 3,934 | 4,170 | 4,889 |
| Draw on a 48 x 48 canvas, then read | 476 | 1,162 | 2,159 | 5,015 |
| Only near, work out a circle at every visit | 351 | 1,059 | 2,196 | 5,606 |
| Only near, work out every circle first | 239 | 475 | 847 | 1,942 |
| Only near, work out a circle when first asked, and keep it | 229 | 477 | 857 | 1,978 |

| 48 x 48 circles | Spread 1 | 2 | 3 | 5 |
|---|---|---|---|---|
| Only near, work out a circle at every visit | 350 | 1,066 | 2,241 | 5,990 |
| Only near, work out every circle first | 722 | 962 | 1,343 | 2,537 |
| Only near, work out a circle when first asked, and keep it | 317 | 669 | 1,130 | 2,436 |

Every way but the canvas gives every light exactly the same colour. The canvas is coarser, so it differs.

**Work it out when first asked, and keep it** is the cheapest or within 2% of it every time. So the compiler doesn't have to
choose. It needs room for every cell, and a mark for each to say it's known: 16 bytes and 1 byte here.

## Not here

Hits, a page to move the knobs, a player for the board, and a real board. Circles
that don't sit on a grid are all tried.
