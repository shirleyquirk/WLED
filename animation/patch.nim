## A patch: layers, each a source and then any stages in any order, and what
## moves them. It's all data. Memory is asked for when a patch is loaded or
## edited, never while it runs.
import core, effects, show, pipeline, hooks
const Tick = 40_000'i64                          ## trails feed back 25 times a second
type
  Source* = enum Off, Flat, sSea, sComet, sTwinkle, sRipples, sAurora, sFire, Frames
  Mix* = enum Over, Add, Multiply, Lighten, Cut  ## Cut: only show what's below where this is bright
  Kind* = enum Trail, Resize, Crush, Spots
  Stage* = object
    kind*: Kind
    dither*: Dither                              ## for Crush
    hooks*: array[3, Hook]                       ## what they are depends on the kind: see `stage`
  Knobs* = enum
    kSpeed, kOne, kTwo, kTone,                   ## the source
    kSlide, kLift, kTurn, kZoom,                 ## the mapping
    kBend, kAmount                               ## how it meets the layers below
  Layer* = object
    source*: Source
    palette*: int
    solid*: bool
    straight*: bool                              ## no canvas: the effect colours the lights where they really are
    way*: From
    mix*: Mix
    hooks*: array[Knobs, Hook]
    stages*: seq[Stage]
  Patch* = object
    cells*: int                                  ## the sources' canvases are this many each way
    layers*: seq[Layer]
    movers*: Movers
  Playing = object                               ## what one layer remembers
    sea: Part[Sea, SeaKnob, Nothing]
    comet: Part[Comet, CometKnob, Nothing]
    twinkle: Part[Twinkle, TwinkleKnob, Nothing]
    ripples: Part[Ripples, RippleKnob, Nothing]
    aurora: Part[Aurora, AuroraKnob, Nothing]
    fire: ref Part[Fire, FireKnob, FireState]
    old: seq[ref Canvas]                         ## one for each stage, nil unless it's a trail
    ticks: int64
  Player* = object
    cells: LightMap
    laid: tuple[cells: int, way: From]           ## what `cells` was made for
    canvas*: Canvas                              ## one, used by each layer in turn
    frames*: Canvas                              ## a video, or live pictures from a page
    playing: seq[Playing]
    us: int64
    lights*: array[MaxLights, Ink]
    when defined(watch):                         ## for a page that shows the stages of one layer
      watched*: int
      seen*: seq[Canvas]                         ## the source, then after each stage. Dots at the end aren't drawn out
      spots*: array[MaxLights, tuple[u, v: float32]]

func stage*(kind: Kind; a = -1'f32; b = -1'f32; c = -1'f32): Stage =
  result = Stage(kind: kind, dither: Diffused)
  result.hooks = case kind
    of Trail: [hook(0, 0.98, 0.85), hook(0.9, 1.1, 1), hook(-0.05, 0.05, 0)]  # length, grow, swirl
    of Resize: [hook(2, 32, 10), Hook(), Hook()]                              # cells each way
    of Crush: [hook(2, 16, 4), Hook(), Hook()]                                # shades
    of Spots: [hook(0.3, 2.5, 1), hook(0, 1, 1), hook(0, 1, 0)]               # size, soft, swell
  for i, v in [a, b, c]:
    if v != -1: result.hooks[i].at = v
func layer*(source: Source; palette = 0; mix = Over; stages: varargs[Stage]): Layer =
  result = Layer(source: source, palette: palette, mix: mix, way: Above, stages: @stages)
  result.hooks = [
    kSpeed: hook(0, 4, 1), kOne: hook(0, 1, 0.4), kTwo: hook(0, 1, 0.4), kTone: hook(0, 1, 0, round = true),
    kSlide: hook(0, 1, 0, round = true), kLift: hook(-0.5, 0.5, 0), kTurn: hook(0, 1, 0, round = true),
    kZoom: hook(0.25, 3, 1), kBend: hook(0, 0.5, 0), kAmount: hook(0, 1, 1)]

proc fit*(p: var Player; patch: Patch) =
  ## Call after loading or editing a patch: finds memory for just what it uses.
  let had = p.playing.len
  p.playing.setLen patch.layers.len
  for i in 0 ..< p.playing.len:
    template was: untyped = p.playing[i]
    if i >= had:
      was.sea.start(seaKnobs)
      was.comet.start(cometKnobs)
      was.twinkle.start(twinkleKnobs)
      was.ripples.start(rippleKnobs)
      was.aurora.start(auroraKnobs)
    if patch.layers[i].source != sFire: was.fire = nil
    elif was.fire == nil:
      new was.fire
      was.fire[].start(fireKnobs)
    was.old.setLen patch.layers[i].stages.len
    for j, s in patch.layers[i].stages:
      if s.kind != Trail: was.old[j] = nil
      elif was.old[j] == nil: new was.old[j]
proc start*(p: var Player; patch: Patch) =
  p.playing.setLen 0
  p.us = 0
  p.fit(patch)

func meet(below, this: Ink; how: Mix; amount: float32): Ink {.inline.} =
  let t = this * amount
  case how
  of Over: t + below * (1 - unit(t.a))
  of Add: below + t
  of Lighten: lighter(below, t)
  of Multiply:
    # Where this layer covers, its colour filters what's below.
    let k = 1 - unit(t.a)
    Ink(r: below.r * (k + t.r), g: below.g * (k + t.g), b: below.b * (k + t.b), a: below.a)
  of Cut: below * mix(1'f32, this.bright, amount)

proc play*(p: var Player; patch: var Patch; map: LightMap; palettes: openArray[Palette]; us: int64) =
  patch.movers.move(float32(us) * 1e-6'f32)
  p.us += us
  for i in 0 ..< map.n: p.lights[i] = Ink()
  for at in 0 ..< patch.layers.len:
    template l: untyped = patch.layers[at]
    template was: untyped = p.playing[at]
    if l.source == Off: continue
    var k: array[Knobs, float32]
    for i, h in l.hooks: k[i] = h.now(patch.movers)
    let straight = l.straight and l.source != Frames
    if not straight and p.laid != (patch.cells, l.way):
      p.canvas.shape(p.cells, patch.cells, patch.cells, l.way)
      p.laid = (patch.cells, l.way)
    p.canvas.wide = patch.cells
    p.canvas.high = patch.cells
    # The palette, moved round by `kTone`.
    var pal {.noinit.}: Palette
    for i in 0 .. 255: pal[i] = palettes[l.palette][(i + int(k[kTone] * 256)) and 255]
    template from0(part, given: untyped) =
      part.speed = k[kSpeed]
      for i, g in given:
        part.knobs[i] = mix(g.lo, g.hi, (if ord(i) == 0: k[kOne] else: k[kTwo]))
      part.advance(us)
      let f = frame(part.effect, part.knobs, part.clock, part.state)
      if straight: p.canvas.paint(f, map, pal, l.solid)          # a cell for each light
      else: p.canvas.paint(f, p.cells, pal, l.solid)
    case l.source
    of Off: discard
    of Flat:
      let c = pal[int(k[kOne] * 255)]
      for i in 0 ..< (if straight: map.n else: p.cells.n): p.canvas.px[i] = Ink(r: c.r, g: c.g, b: c.b, a: 1)
    of sSea: from0(was.sea, seaKnobs)
    of sComet: from0(was.comet, cometKnobs)
    of sTwinkle: from0(was.twinkle, twinkleKnobs)
    of sRipples: from0(was.ripples, rippleKnobs)
    of sAurora: from0(was.aurora, auroraKnobs)
    of sFire: from0(was.fire[], fireKnobs)
    of Frames: p.canvas = p.frames
    if straight:
      for i in 0 ..< map.n: p.lights[i] = p.lights[i].meet(p.canvas.px[i], l.mix, k[kAmount])
      continue
    template watch() =
      when defined(watch):
        if at == p.watched: p.seen.add p.canvas
    when defined(watch):
      if at == p.watched: p.seen.setLen 0
    watch()
    let due = p.us div Tick
    var dots: Dots
    for j, s in l.stages:
      let (a, b, c) = (s.hooks[0].now(patch.movers), s.hooks[1].now(patch.movers), s.hooks[2].now(patch.movers))
      case s.kind
      of Trail:
        template old: untyped = was.old[j][]
        if old.wide != p.canvas.wide or old.high != p.canvas.high:
          old = Canvas(wide: p.canvas.wide, high: p.canvas.high)
        for _ in 1 .. min(3, due - was.ticks): p.canvas.trail(old, a, 1 / b, c)
        p.canvas.over(old)
      of Resize:
        let n = int(a + 0.5'f32)
        if n != p.canvas.wide: p.canvas = p.canvas.resized(n, n)
      of Crush: p.canvas.crush(a, s.dither)
      of Spots:
        dots = Dots(size: a, soft: b, swell: c)
        # Last of all, they're only worked out where a light is looking.
        if j < l.stages.high: p.canvas = p.canvas.spotted(dots, patch.cells, patch.cells)
      watch()
    was.ticks = due
    let
      round = l.stages.len > 0 and l.stages[^1].kind == Spots
      look = Mapping(way: l.way, slide: k[kSlide], lift: k[kLift], turn: k[kTurn], zoom: 1 / k[kZoom]).look
      bend = k[kBend]
    for i in 0 ..< map.n:
      var (u, v) = look.at(map, i)
      if bend > 0:                               # what's below pushes where this one looks
        let push = (p.lights[i].bright - 0.5'f32) * bend
        u += push
        v += push
      when defined(watch):
        if at == p.watched: p.spots[i] = (u, v)
      p.lights[i] = p.lights[i].meet((if round: p.canvas.see(dots, u, v) else: p.canvas.cell(u, v)), l.mix, k[kAmount])
