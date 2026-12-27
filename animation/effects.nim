## Six effects. The first five have no state at all: ask for any moment and there it is.
import core

# --- Sea: three swells crossing the tree, white where they meet ---------------
type
  Sea* = object
  SeaKnob* = enum Swell, Foam
  SeaFrame*[T] = object
    a, b, c, scale, foam: T
const seaKnobs*: array[SeaKnob, Knob] = [knob(0.4, 4, 1.6), knob(0, 1, 0.5)]

func frame*[T, C](e: Sea; k: array[SeaKnob, T]; clock: C; s: Nothing): SeaFrame[T] =
  SeaFrame[T](a: clock.turn(7), b: clock.turn(11), c: clock.turn(17), scale: k[Swell], foam: k[Foam])

func shade*[T](f: SeaFrame[T]; l: Light[T]; pal: Palette): Colour[T] {.inline.} =
  let
    a = wave((l.x * 0.7'f32 + l.y) * f.scale + f.a)
    b = wave((l.z * 0.9'f32 - l.y * 0.6'f32) * f.scale * 1.3'f32 - f.b)
    c = wave((l.x - l.z) * f.scale * 0.6'f32 + f.c)
    height = (a + b + c) * 0.1667'f32 + 0.5'f32
    crest = unit(height * 5'f32 - 3.6'f32) * f.foam
  pal.ink(height * 0.9'f32) * (0.15'f32 + height * height * 0.85'f32) +
    Colour[T](r: crest, g: crest, b: crest)

# --- Comet: winds up the tree. Its tail is when it passed, not what it left behind
type
  Comet* = object
  CometKnob* = enum Tail, Turns
  CometFrame*[T] = object
    head, longer, turns, share, tone: T
const cometKnobs*: array[CometKnob, Knob] = [knob(1, 20, 3), knob(1, 9, 5)]

func frame*[T, C](e: Comet; k: array[CometKnob, T]; clock: C; s: Nothing): CometFrame[T] =
  CometFrame[T](head: clock.turn(6), longer: k[Tail], turns: k[Turns],
    share: over(k[Turns] + 1.5'f32), tone: clock.turn(41))

func shade*[T](f: CometFrame[T]; l: Light[T]; pal: Palette): Colour[T] {.inline.} =
  let
    storey = floor(l.y * f.turns - l.turn + 0.5'f32)            # which time round
    off = l.y * f.turns - l.turn - storey                       # how far off the path
    path = (storey + l.turn + 1'f32) * f.share                  # how far along it
    since = fract(f.head - path)
  pal.ink(f.tone + since * 0.5'f32) * (fade(since * f.longer) * bump(off, 2.5'f32))

# --- Twinkle: each light has its own time of day -------------------------------
type
  Twinkle* = object
  TwinkleKnob* = enum Busy, Glow
  TwinkleFrame*[T] = object
    n, t, busy, glow: T
const twinkleKnobs*: array[TwinkleKnob, Knob] = [knob(0.02, 1, 0.35), knob(0, 0.3, 0.04)]

func frame*[T, C](e: Twinkle; k: array[TwinkleKnob, T]; clock: C; s: Nothing): TwinkleFrame[T] =
  TwinkleFrame[T](n: clock.count(3), t: clock.turn(3), busy: k[Busy], glow: k[Glow])

func shade*[T](f: TwinkleFrame[T]; l: Light[T]; pal: Palette): Colour[T] {.inline.} =
  let
    mine = f.t + luck(l.id, 7'f32)                              # out of step with the rest
    round = f.n + floor(mine)
    dice = luck(l.id, round)
    lit = unit((f.busy - dice) * 1000'f32)
    t = fract(mine)
  pal.ink(luck(round, l.id)) * (f.glow + lit * fade(t) * unit(t * 12'f32))

# --- Ripples: shells of light growing from places chosen by luck -----------------
type
  Ripples* = object
  RippleKnob* = enum Width, Reach
  Ripple[T] = object
    x, y, z, r, level, tone: T
  RippleFrame*[T] = object
    each: array[3, Ripple[T]]
    sharp: T
const rippleKnobs*: array[RippleKnob, Knob] = [knob(2, 20, 7), knob(0.5, 2, 1.2)]

func frame*[T, C](e: Ripples; k: array[RippleKnob, T]; clock: C; s: Nothing): RippleFrame[T] =
  result.sharp = k[Width]
  template one(i: int; every: static float) =
    let (n, t) = (clock.count(every), clock.turn(every))
    let angle = luck(n, 10'f32 + i)
    result.each[i] = Ripple[T](x: wave(angle) * 0.35'f32, z: wave(angle + 0.25'f32) * 0.35'f32,
      y: luck(n, 20'f32 + i), r: t * k[Reach], level: 1'f32 - t, tone: luck(n, 30'f32 + i))
  one(0, 2.9)
  one(1, 3.7)
  one(2, 4.3)

func shade*[T](f: RippleFrame[T]; l: Light[T]; pal: Palette): Colour[T] {.inline.} =
  template one(i: int): Colour[T] =
    let
      w = f.each[i]
      (dx, dy, dz) = (l.x - w.x, l.y - w.y, l.z - w.z)
    pal.ink(w.tone) * (bump(root(dx * dx + dy * dy + dz * dz) - w.r, f.sharp) * w.level)
  one(0) + one(1) + one(2)

# --- Aurora: noise drifting through the space the tree is in ----------------------
type
  Aurora* = object
  AuroraKnob* = enum Size, Contrast
  AuroraFrame*[T] = object
    lift, along, size, hard: T
const auroraKnobs*: array[AuroraKnob, Knob] = [knob(1, 8, 3), knob(1, 6, 3)]

func frame*[T, C](e: Aurora; k: array[AuroraKnob, T]; clock: C; s: Nothing): AuroraFrame[T] =
  AuroraFrame[T](lift: clock.count(4) + clock.turn(4), along: clock.turn(60), size: k[Size], hard: k[Contrast])

func shade*[T](f: AuroraFrame[T]; l: Light[T]; pal: Palette): Colour[T] {.inline.} =
  let n = noise(l.x * f.size + 40'f32, l.y * f.size * 0.5'f32 + 40'f32 - f.lift, l.z * f.size + 40'f32)
  pal.ink(n + f.along) * unit((n - 0.5'f32) * f.hard + 0.5'f32)

# --- Fire: has a state, a small picture wrapped round the tree ----------------------
const
  FireWide* = 32
  FireHigh* = 24
type
  Fire* = object
  FireKnob* = enum Fuel, Cooling
  Heat = array[FireHigh, array[FireWide, float32]]             # row 0 is the bottom
  FireState* = object
    last, next: Heat
    tick: float32
  FireFrame* = object
    s: ptr FireState
    part: float32
const
  FireStep* = 40_000'i64                                       # microseconds
  fireKnobs*: array[FireKnob, Knob] = [knob(0, 1, 0.6), knob(0.02, 0.2, 0.07)]

func step*(e: Fire; s: var FireState; k: array[FireKnob, float32]) =
  s.last = s.next
  s.tick = float32((int32(s.tick) + 1) and 0xfffff)
  for x in 0 ..< FireWide:
    s.next[0][x] = 0.5'f32 * s.last[0][x] + 0.5'f32 * unit(k[Fuel] * 2'f32 * luck(s.tick, float32(x)))
    for y in 1 ..< FireHigh:
      template under(dx: int): float32 = s.last[y - 1][(x + dx) and (FireWide - 1)]
      let cool = k[Cooling] * luck(s.tick, float32(y * FireWide + x))
      s.next[y][x] = most(0'f32, under(0) * 0.6'f32 + (under(-1) + under(1)) * 0.2'f32 - cool)

func frame*(e: Fire; k: array[FireKnob, float32]; clock: Clock; s: var FireState): FireFrame =
  FireFrame(s: addr s, part: float32(clock.us mod FireStep) * float32(1 / 40_000))

func shade*(f: FireFrame; l: Light[float32]; pal: Palette): Colour[float32] {.inline.} =
  let
    u = l.turn * float32(FireWide)
    v = unit(l.y) * float32(FireHigh - 2)
    (x, y) = (int(u), int(v))
    (fu, fv) = (u - float32(x), v - float32(y))
  template heat(g: Heat): float32 =
    let (x0, x1) = (x and (FireWide - 1), (x + 1) and (FireWide - 1))
    mix(mix(g[y][x0], g[y][x1], fu), mix(g[y + 1][x0], g[y + 1][x1], fu), fv)
  let h = unit(mix(heat(f.s.last), heat(f.s.next), f.part))
  pal.ink(h * 0.75'f32) * h                                # not all the way: palettes go round
