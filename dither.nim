## Dithering: brightness 0..1 to a few shades.
import dreambox

type
  Light* = Grid[float]          # brightness 0..1
  Dither* = enum
    None = "none", Bayer = "bayer", Noise = "noise",
    Floyd = "floyd", Atkinson = "atkinson"
  Spill = tuple[dx, dy: int; share: float]

const
  FloydSpill: array[4, Spill] = [(1, 0, 7/16), (-1, 1, 3/16), (0, 1, 5/16), (1, 1, 1/16)]
  AtkinsonSpill: array[6, Spill] = [(1, 0, 1/8), (2, 0, 1/8), (-1, 1, 1/8),
                                    (0, 1, 1/8), (1, 1, 1/8), (0, 2, 1/8)]

func bayer(x, y: int): float =
  ## 8x8 threshold: interleave the bits of x xor y with the bits of y.
  var v = 0
  for b in 0 .. 2:
    v = v or (((x xor y) shr b) and 1) shl (5 - 2 * b)
    v = v or ((y shr b) and 1) shl (4 - 2 * b)
  (v.float + 0.5) / 64

func diffuse(src: Light; dst: var Frame; shades: int; spill: openArray[Spill]) =
  let top = float(shades - 1)
  var work = src.cells
  for y in 0 ..< src.h:
    for x in 0 ..< src.w:
      let
        i = y * src.w + x
        q = max(0, min(shades - 1, int(max(0.0, work[i]) * top + 0.5)))
        miss = work[i] - q.float / top
      dst.cells[i] = q.uint8
      for s in spill:
        let (tx, ty) = (x + s.dx, y + s.dy)
        if tx >= 0 and tx < src.w and ty < src.h:
          work[ty * src.w + tx] += miss * s.share

func dither*(src: Light; dst: var Frame; shades: int; how: Dither; d: var Dice) =
  case how
  of Floyd: src.diffuse(dst, shades, FloydSpill)
  of Atkinson: src.diffuse(dst, shades, AtkinsonSpill)
  of None, Bayer, Noise:
    # None cuts brightness into equal bins. The others round between shades,
    # with a threshold that varies, so they span one fewer.
    for y in 0 ..< src.h:
      for x in 0 ..< src.w:
        let
          u = src[x, y]
          v = case how
              of Bayer: u * float(shades - 1) + bayer(x, y)
              of Noise: u * float(shades - 1) + d.roll
              of None: u * shades.float
              of Floyd, Atkinson: 0.0            # handled above
        dst[x, y] = min(shades - 1, int(v)).uint8
