## The whole framework an effect sees. Nothing here does I/O or allocates.
##
## An effect is up to three small functions:
##   step    optional: move its state on by one tick, always the same length
##   frame   once a frame: turn the time and the knobs into a few numbers
##   shade   once a light: from those numbers and where the light is, its colour
##
## `T` is always float32 today. It was opened up to send effects as data, an idea
## that patches replaced.
const MaxLights* = 1024

type
  Colour*[T] = object            ## linear light: 1 is full on, and more is allowed
    r*, g*, b*: T
  Light*[T] = object             ## where one light is; the tree is 1 high
    x*, y*, z*: T                ## from the trunk's foot: right, up, towards you
    turn*, radius*: T            ## the same place seen from above: 0..1 round, and out
    id*: T                       ## its number on the wire
  LightMap* = object
    n*: int
    x*, y*, z*, turn*, radius*, id*: array[MaxLights, float32]
  Palette* = array[256, Colour[float32]]
  Clock* = object                ## the effect's own time. Speed has already been applied
    us*: int64
  Knob* = object
    lo*, hi*, start*: float32
  Nothing* = object              ## the state of an effect that has none

# --- numbers ---------------------------------------------------------------
func floor*(a: float32): float32 {.inline.} =
  result = float32(int32(a))
  if result > a: result -= 1
func fract*(a: float32): float32 {.inline.} = a - floor(a)
func least*(a, b: float32): float32 {.inline.} = (if a < b: a else: b)
func most*(a, b: float32): float32 {.inline.} = (if a > b: a else: b)
when defined(js):
  func sqrtJs(a: float32): float32 {.importjs: "Math.sqrt(#)".}
func root*(a: float32): float32 {.inline.} =
  ## Square root of 0..4 or so, within 0.2%: the chip has no fast one.
  when defined(js): sqrtJs(a)                    # where the trick is slow, and this isn't
  else:
    let a = most(a, 1e-6'f32)
    var y = cast[float32](0x5f3759df'i32 - (cast[int32](a) shr 1))
    y = y * (1.5'f32 - 0.5'f32 * a * y * y)
    a * y
func over*(a: float32): float32 {.inline.} = 1'f32 / a      ## slow: best in `frame`
func wave*(turns: float32): float32 {.inline.} =
  ## A sine from -1 to 1, one for each whole turn. Within 0.0011.
  let x = turns - floor(turns + 0.5'f32)
  let y = x * (8'f32 - 16'f32 * abs(x))
  y * (0.775'f32 + 0.225'f32 * abs(y))
func bits(a: float32): uint32 {.inline.} = cast[uint32](int32(a))
func mixed(h: uint32): uint32 {.inline.} =
  var h = h
  h = (h xor (h shr 15)) * 0x2c1b3c6d'u32
  h = (h xor (h shr 12)) * 0x297a2d39'u32
  h xor (h shr 15)
func luck*(a, b: float32): float32 {.inline.} =
  ## 0..1, always the same for the same two whole numbers. Instead of dice.
  float32(mixed(bits(a) * 0x9e3779b1'u32 + bits(b) * 0x85ebca77'u32 + 0x3c6ef372'u32) shr 8) * (1 / 16777216'f32)
func noise*(x, y, z: float32): float32 =
  ## Smooth and random, 0..1, changing over a distance of about 1.
  let (fx, fy, fz) = (floor(x), floor(y), floor(z))
  let base = bits(fx) * 0x9e3779b1'u32 + bits(fy) * 0x85ebca77'u32 + bits(fz) * 0xc2b2ae3d'u32
  template ease(t: float32): float32 = t * t * (3 - 2 * t)
  let (u, v, w) = (ease(x - fx), ease(y - fy), ease(z - fz))
  template at(o: uint32): float32 = float32(mixed(base + o) shr 8) * (1 / 16777216'f32)
  template lerp(a, b, t: float32): float32 = (let p = a; p + (b - p) * t)
  template face(o: uint32): float32 =
    lerp(lerp(at(o), at(o + 0x9e3779b1'u32), u),
         lerp(at(o + 0x85ebca77'u32), at(o + 0x85ebca77'u32 + 0x9e3779b1'u32), u), v)
  lerp(face(0), face(0xc2b2ae3d'u32), w)

# --- time ------------------------------------------------------------------
# Periods are `static`: the compiler refuses one that hangs on a knob, because
# changing it would make the picture jump. Speed belongs to the clock instead.
func turn*(c: Clock; seconds: static float): float32 {.inline.} =
  ## 0..1 every so many seconds. Exact, however long it has been running.
  const p = int64(seconds * 1e6)
  float32(c.us mod p) * float32(1 / float64(p))
func count*(c: Clock; seconds: static float): float32 {.inline.} =
  ## How many of those have gone by: 0, 1, 2 ...
  const p = int64(seconds * 1e6)
  float32((c.us div p) and 0xfffff)
func run*(c: var Clock; realUs: int64; speed: float32) {.inline.} =
  c.us += int64(float32(realUs) * speed)

# --- made of those, for any T ------------------------------------------------
func unit*[T](a: T): T {.inline.} =
  mixin least, most
  least(most(a, 0'f32), 1'f32)
func fade*[T](age: T): T {.inline.} =
  ## 1 at 0, dying away smoothly to nothing at 1: a tail.
  let a = unit(1'f32 - age)
  a * a * a
func bump*[T, W](off: T; width: W): T {.inline.} =
  ## 1 where `off` is 0, 0 beyond `width`.
  mixin abs
  unit(1'f32 - abs(off) * width)
func mix*[T](a, b, t: T): T {.inline.} = a + (b - a) * t
func `+`*[T](a, b: Colour[T]): Colour[T] {.inline.} = Colour[T](r: a.r + b.r, g: a.g + b.g, b: a.b + b.b)
func `*`*[T](a: Colour[T]; k: T): Colour[T] {.inline.} = Colour[T](r: a.r * k, g: a.g * k, b: a.b * k)
func ink*(p: Palette; tone: float32): Colour[float32] {.inline.} =
  ## The palette's colour at 0..1, round and round.
  p[int32(tone * 256'f32) and 255]

func light*(m: LightMap; i: int): Light[float32] {.inline.} =
  Light[float32](x: m.x[i], y: m.y[i], z: m.z[i], turn: m.turn[i], radius: m.radius[i], id: m.id[i])
func knob*(lo, hi, start: float32): Knob = Knob(lo: lo, hi: hi, start: start)
