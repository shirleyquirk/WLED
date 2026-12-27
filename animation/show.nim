## Runs effects: their clocks, their state, the fade from one to the next, and
## the last stage, from linear light to the bytes on the wire.
import core
const Block* = 64
type
  Pixels* = array[Block, Colour[float32]]
  Part*[E; K; S] = object                       ## one effect being shown
    effect*: E
    knobs*: array[K, float32]
    state*: S
    clock*: Clock
    speed*: float32
    ticks: int64
  Output* = object
    brightness*: float32
    left: array[MaxLights * 3, uint8]           ## what rounding still owes each light

func start*[E, K, S](p: var Part[E, K, S]; knobs: array[K, Knob]) =
  p = default(Part[E, K, S])
  for i, k in knobs: p.knobs[i] = k.start
  p.speed = 1

proc advance*[E, K, S](p: var Part[E, K, S]; realUs: int64) =
  p.clock.run(realUs, p.speed)
  when S isnot Nothing:
    mixin step
    const tick = 40_000'i64
    let due = p.clock.us div tick
    for _ in 1 .. min(5, due - p.ticks):         # after a stall, don't try to catch up
      p.effect.step(p.state, p.knobs)
    p.ticks = due

template eachBlock*(map: LightMap; first, n, body: untyped) =
  var first = 0
  while first < map.n:
    let n = min(Block, map.n - first)
    body
    first += Block

func shadeBlock*[F](f: F; map: LightMap; pal: Palette; first, n: int; px: var Pixels; share: float32) =
  mixin shade
  for i in 0 ..< n:
    let c = f.shade(map.light(first + i), pal)
    px[i] = px[i] + c * share

func settle*(o: var Output; px: Pixels; first, n: int; wire: var openArray[uint8]) =
  ## Brightness, then 16 bits to 8, passing on what's rounded off to the next frame.
  for i in 0 ..< n:
    template one(c: int; v: float32) =
      let at = (first + i) * 3 + c
      let want = int32(unit(v * o.brightness) * 65280'f32) + int32(o.left[at])
      wire[at] = uint8(want shr 8)
      o.left[at] = uint8(want and 255)
    one(0, px[i].r)
    one(1, px[i].g)
    one(2, px[i].b)
