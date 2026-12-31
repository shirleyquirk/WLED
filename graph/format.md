# The graph format

**A proposal.** This is what a page sends to a board: one patch, as a list of steps, in 100 to 800 bytes. `Format.hs`
writes and reads it, and `player.nim` reads and plays it.

## Rules

- **One list holds everything.** A step is a sum, such as `plus`, or a node, such as `stamp`. Steps count from 0.
- **A step uses only steps before it,** so running them in order works. `before` is the exception: it names a later grid,
  and gives what that grid was on the last tick. It is the only way to make a loop.
- **A board checks a patch before it runs any of it,** and refuses the whole patch if one check fails. It keeps running
  the old one.
- **A board refuses a kind of step it doesn't know.** It never skips one.
- **Nothing in a patch can run for ever or ask for memory later.** Steps can't repeat, and every grid says its size.
- **Memory ticks at the rate in the header,** whatever the frame rate, so a trail is the same length on any board.
  `before` shows its grid as it was at the start of the tick before this one, and nothing on the first. If no frame landed
  there, the player works that tick out. Everything else follows the clock.
- **Colours are linear.** The board's output does any gamma.

## Bytes

A *whole* is a whole number from 0, seven bits to a byte, smallest first. The top bit says there's more. A *fraction* is a
32-bit float, smallest byte first. It must be finite.

| Part | Bytes |
|---|---|
| Start | `PTCH`, then the version, 1 |
| Ticks a second | One byte, not 0 |
| Knobs | A whole for how many, up to 64. Each has its name's length, the name in UTF-8 (up to 64 bytes), and three fractions: start, lowest, highest |
| Palettes | A whole for how many, up to 32. Each has how many colours, 2 to 32, then three fractions for each: red, green, blue |
| Steps | A whole for how many, up to 4,096. Each is one byte for its kind, then what it holds |
| Output | A whole: the step whose lights are shown |

A step names another by how far back it is, so the last one is 1. `before` names its grid by how far on it is.

## Steps

`n` is an earlier number, and `g` an earlier grid. A part is 0 to 4: x, y, red, green, blue.

| Kind | Name | Holds | Gives |
|---|---|---|---|
| 1 | `const` | Fraction | A number |
| 2 | `time` | | Seconds |
| 3 | `knob` | Which knob | Where the knob is now |
| 4 | `each` | `g` or `place`, part | One number for each cell, or each light |
| 5 | `beside` | `g`, across, up, part | The same from a cell nearby. Across and up can be below 0: 0, -1, 1, -2 are sent as 0, 1, 2, 3 |
| 6 | `inside` | x or y | The place inside a stamp, -1 to 1 |
| 7 to 11 | `plus`, `minus`, `times`, `divide`, `larger` | `n`, `n` | Dividing by 0 gives 0 |
| 12 to 15 | `size`, `sign`, `wave`, `root` | `n` | `wave` is sin(2πn). `root` of less than 0 is 0 |
| 16 | `clamp` | Lowest, highest, `n` | |
| 17 | `quantise` | How many steps, `n` | Halfway goes to the even one. So it does in `diffuse` |
| 18 | `pick` | Which palette, red, green or blue, `n` | One part of a colour |
| 32 | `cells` | Wide, high | An empty grid. Sides are 1 to 255 |
| 33 | `fill` | `g`, four `n` for red, green, blue, cover | A grid |
| 34 | `diffuse` | How many shades, `g` | A grid |
| 35 | `draw` | Wide, high, a shape | A grid |
| 36 | `before` | Wide, high, a later grid | A grid |
| 37 | `lighten` | `g`, `g` | A grid |
| 38 | `dim` | `n`, `g` | A grid |
| 39 | `stamp` | 0 for brightest or 1 for on top, then `n` for x, y, size, red, green, blue, cover | A shape |
| 40 | `place` | | Where each light is |
| 41 | `look` | `n` for x, `n` for y, a grid or a shape | Lights |
| 42 | `over` | Lights in front, lights behind | Lights |

## Checks before running

- Every byte is used, and nothing is cut short.
- Each input is an earlier step of the right kind.
- Numbers that are used together come from grids of the same size, or are the same everywhere.
- `inside` is used only in a stamp's colour, and `beside` only in `fill`.
- A loop comes back the size it started.
- The memory it needs is there. A player asks for all of it before the first frame.

## Still to decide

- **How a knob moves.** Proposed: a separate message with the knob's number and a fraction. The patch isn't sent again.
  When a new patch has a knob of the same name, it keeps its place.
- **Pointing at the line to blame.** A board can say which step it refused. The page needs to keep which line made it.
- **How much time is too much.** A player refuses a patch that needs too much memory, but not one that's too slow. Each
  board should say how much of both it has, and the page should add up the patch first.
- **Hits.** Beats and notes have no steps yet.
