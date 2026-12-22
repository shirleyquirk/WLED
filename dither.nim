## Dithering: brightness 0..1 to a few shades, on any shape.
import dreambox

type
  Light* = seq[float]           # brightness 0..1, one per cell
  Dither* = enum
    None = "none", Bayer = "bayer", Noise = "noise",
    Floyd = "floyd", Atkinson = "atkinson",
    Golden = "golden", String = "string", Time = "time"
  Debt* = seq[float]            # what each cell still owes: only Time keeps it

func bayer(x, y: int): float =
  ## 8x8 threshold: interleave the bits of x xor y with the bits of y.
  var v = 0
  for b in 0 .. 2:
    v = v or (((x xor y) shr b) and 1) shl (5 - 2 * b)
    v = v or ((y shr b) and 1) shl (4 - 2 * b)
  (v.float + 0.5) / 64

func golden(i: int): float =
  ## Steps of the golden ratio never bunch up, however long the run.
  let v = (i.float + 0.5) * 0.6180339887498949
  v - float(int(v))

func diffuse(src: Light; dst: var Frame; shades: int; how: Dither; s: Shape) =
  ## Hand each cell's rounding error to neighbours that haven't been done yet.
  let top = float(shades - 1)
  var work = src
  for i in 0 ..< src.len:
    let
      q = max(0, min(shades - 1, int(max(0.0, work[i]) * top + 0.5)))
      miss = work[i] - q.float / top
      right = s.right[i]
      below = s.below[i]
    dst[i] = q.uint8
    template give(cell: int; share: float) =
      if cell != Off: work[cell] += miss * share
    case how
    of Floyd:
      give right, 7/16
      give s.left.beside(below), 3/16
      give below, 5/16
      give s.right.beside(below), 1/16
    of Atkinson:
      give right, 1/8
      give s.right.beside(right), 1/8
      give s.left.beside(below), 1/8
      give below, 1/8
      give s.right.beside(below), 1/8
      give s.below.beside(below), 1/8
    else:                                        # String: straight along
      give right, 1.0

func dither*(src: Light; dst: var Frame; shades: int; how: Dither; s: Shape;
             debt: var Debt; d: var Dice) =
  let top = float(shades - 1)
  template cut(v: float): uint8 = min(shades - 1, int(v)).uint8
  case how
  of Floyd, Atkinson, String: src.diffuse(dst, shades, how, s)
  # None cuts brightness into equal bins. The rest round between shades, with
  # a threshold that varies, so they span one fewer.
  of None:
    for i, u in src: dst[i] = cut(u * shades.float)
  of Bayer:
    for i, u in src: dst[i] = cut(u * top + bayer(s.x[i], s.y[i]))
  of Golden:
    for i, u in src: dst[i] = cut(u * top + golden(i))
  of Noise:
    for i, u in src: dst[i] = cut(u * top + d.roll)
  of Time:                                       # the error waits for the next frame
    if debt.len != src.len:
      debt = newSeq[float](src.len)              # start out of step, or all blink as one
      for i in 0 ..< src.len: debt[i] = (golden(i) - 0.5) / top
    for i, u in src:
      let want = u + debt[i]
      dst[i] = cut(max(0.0, want * top + 0.5))
      debt[i] = max(-1.0, min(1.0, want - dst[i].float / top))
