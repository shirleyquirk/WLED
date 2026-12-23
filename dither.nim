## Dithering: brightness 0..1 to a few shades, on any shape.
import dreambox

type
  Light* = seq[Real]            # brightness 0..1, one per cell
  Dither* = enum
    None = "none", Bayer = "bayer", Noise = "noise",
    Floyd = "floyd", Atkinson = "atkinson",
    Golden = "golden", String = "string", Time = "time"
  Debt* = seq[Real]             # what each cell still owes: only Time keeps it

func bayer(x, y: int): Real =
  ## 8x8 threshold: interleave the bits of x xor y with the bits of y.
  var v = 0
  for b in 0 .. 2:
    v = v or (((x xor y) shr b) and 1) shl (5 - 2 * b)
    v = v or ((y shr b) and 1) shl (4 - 2 * b)
  (Real(v) + 0.5) / 64

func golden(i: int): Real =
  ## Steps of the golden ratio never bunch up, however long the run.
  let v = (i.float + 0.5) * 0.6180339887498949
  Real(v - float(int(v)))

template ditherBy*(light: var Light; dst: var Frame; shades: int; how: Dither;
                   debt: var Debt; d: var Dice; leftOf, rightOf, belowOf, xOf, yOf: untyped) =
  ## `light` is used up. The last five say how cells are arranged, given a cell.
  let top = Real(shades - 1)
  template cut(v: Real): uint8 = min(shades - 1, int(v)).uint8
  case how
  of Floyd, Atkinson, String:
    # Hand each cell's rounding error to neighbours that haven't been done yet.
    for i in 0 ..< light.len:
      let
        q = max(0, min(shades - 1, int(max(Real(0), light[i]) * top + 0.5)))
        miss = light[i] - Real(q) / top
        right = rightOf(i)
        below = belowOf(i)
      dst[i] = q.uint8
      template give(cell: int; share: Real) =
        let to = cell
        if to != Off: light[to] += miss * share
      if how == String: give right, 1.0
      else:
        let
          (behind, ahead) = if below == Off: (Off, Off) else: (leftOf(below), rightOf(below))
        if how == Floyd:
          give right, 7/16
          give behind, 3/16
          give below, 5/16
          give ahead, 1/16
        else:
          give right, 1/8
          give (if right == Off: Off else: rightOf(right)), 1/8
          give behind, 1/8
          give below, 1/8
          give ahead, 1/8
          give (if below == Off: Off else: belowOf(below)), 1/8
  # None cuts brightness into equal bins. The rest round between shades, with
  # a threshold that varies, so they span one fewer.
  of None:
    for i, u in light: dst[i] = cut(u * Real(shades))
  of Bayer:
    for i, u in light: dst[i] = cut(u * top + bayer(xOf(i), yOf(i)))
  of Golden:
    for i, u in light: dst[i] = cut(u * top + golden(i))
  of Noise:
    for i, u in light: dst[i] = cut(u * top + d.roll)
  of Time:                                       # the error waits for the next frame
    if debt.len != light.len:
      debt = newSeq[Real](light.len)             # start out of step, or all blink as one
      for i in 0 ..< light.len: debt[i] = (golden(i) - 0.5) / top
    for i, u in light:
      let want = u + debt[i]
      dst[i] = cut(max(Real(0), want * top + 0.5))
      debt[i] = max(Real(-1), min(Real(1), want - Real(dst[i]) / top))

func dither*(src: Light; dst: var Frame; shades: int; how: Dither; s: Shape;
             debt: var Debt; d: var Dice) =
  var work = src
  template leftOf(i: int): int = s.left[i]
  template rightOf(i: int): int = s.right[i]
  template belowOf(i: int): int = s.below[i]
  template xOf(i: int): int = s.x[i]
  template yOf(i: int): int = s.y[i]
  ditherBy(work, dst, shades, how, debt, d, leftOf, rightOf, belowOf, xOf, yOf)
