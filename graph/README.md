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

## Not here

Knobs that move, hits, a player for the board, and any idea of cost. For each cell, `look` tries every circle. A real one
has to try only those nearby.
