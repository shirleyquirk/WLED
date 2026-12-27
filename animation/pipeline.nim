## Picture, dither, dots, mapping. Each stage only knows the canvas it's given.
##
##   source    paints a canvas: an effect, a video, Dreambox, frames from a page
##   trail     feeds the picture back into itself, for smears and tunnels
##   resize    more cells, or fewer
##   crush     fewer shades, dithered
##   spots     each cell is a round dot with soft edges, and dots may overlap
##   mapping   where on the canvas each light is looking. It can move too
import std/math except floor
import core, show
const
  MaxCells* {.intdefine.} = 1024
  Fit* = 0.88'f32                                ## shrinks the tree seen from above to sit inside the canvas
type
  Ink* = object                                  ## a colour, and how much it covers
    r*, g*, b*, a*: float32                      ## the colour is already times `a`
  Canvas* = object
    wide*, high*: int
    px*: array[MaxCells, Ink]                    ## row 0 is the bottom
  Dither* = enum NoDither, Pattern, Diffused
  Dots* = object
    size*: float32                               ## radius: 0.5 just touches the next dot
    soft*: float32                               ## 0 a flat disc, 1 fading from the middle
    swell*: float32                              ## how far a dot's brightness decides its size
  From* = enum Wrapped, Front, Above             ## how the tree is laid on the canvas
  Mapping* = object
    way*: From
    slide*, lift*, turn*, zoom*: float32
  Look* = object                                 ## a mapping, worked out for this frame
    way: From
    a, b, c, d, u, v: float32

func `+`*(p, q: Ink): Ink {.inline.} = Ink(r: p.r + q.r, g: p.g + q.g, b: p.b + q.b, a: p.a + q.a)
func `*`*(p: Ink; k: float32): Ink {.inline.} = Ink(r: p.r * k, g: p.g * k, b: p.b * k, a: p.a * k)
func bright*(p: Ink): float32 {.inline.} = unit(most(p.r, most(p.g, p.b)))

func shape*(c: var Canvas; map: var LightMap; wide, high: int; way = Wrapped) =
  ## Any effect can paint a canvas: a cell is a light on a plain cone. This is
  ## where those are, for a cone laid out as `way` says.
  c.wide = wide
  c.high = high
  map.n = wide * high
  for i in 0 ..< map.n:
    let
      across = (float32(i mod wide) + 0.5'f32) / float32(wide)
      up = (float32(i div wide) + 0.5'f32) / float32(high)
    var (turn, y, radius) = (across, up, 0.55'f32 * (1 - up))
    if way == Above:                             # the tip is in the middle, the foot round the edge
      radius = hypot(across - 0.5'f32, up - 0.5'f32) / Fit
      turn = fract(arctan2(across - 0.5'f32, up - 0.5'f32) / TAU.float32)
      y = most(0, 1 - radius / 0.55'f32)
    map.turn[i] = turn
    map.y[i] = y
    map.radius[i] = radius
    map.x[i] = wave(turn) * radius
    map.z[i] = wave(turn + 0.25'f32) * radius
    map.id[i] = float32(i)

func paint*[F](c: var Canvas; f: F; cells: LightMap; pal: Palette; solid: bool) =
  ## Black is clear, unless it's `solid`.
  cells.eachBlock(first, n):
    var px: Pixels
    f.shadeBlock(cells, pal, first, n, px, 1)
    for i in 0 ..< n:
      let p = Ink(r: px[i].r, g: px[i].g, b: px[i].b, a: 1)
      c.px[first + i] = Ink(r: p.r, g: p.g, b: p.b, a: (if solid: 1'f32 else: p.bright))
func lighter*(p, q: Ink): Ink {.inline.} = Ink(r: most(p.r, q.r), g: most(p.g, q.g), b: most(p.b, q.b), a: most(p.a, q.a))
func blend*(c: Canvas; x, y: float32): Ink =
  ## The four cells nearest a place. Nothing beyond the edge.
  let
    (gx, gy) = (x - 0.5'f32, y - 0.5'f32)
    (x0, y0) = (int32(floor(gx)), int32(floor(gy)))
    (fx, fy) = (gx - float32(x0), gy - float32(y0))
  template one(ox, oy: int32; k: float32) =
    if x0 + ox >= 0 and x0 + ox < c.wide and y0 + oy >= 0 and y0 + oy < c.high:
      result = result + c.px[(y0 + oy) * c.wide.int32 + x0 + ox] * k
  one(0, 0, (1 - fx) * (1 - fy))
  one(1, 0, fx * (1 - fy))
  one(0, 1, (1 - fx) * fy)
  one(1, 1, fx * fy)
func trail*(c: var Canvas; old: var Canvas; keep, zoom, turn: float32) =
  ## One tick of the picture feeding back on itself: what was there, a little
  ## bigger and turned, fades behind what's there now.
  let (s, k) = (wave(turn) * zoom, wave(turn + 0.25'f32) * zoom)
  let was = old
  for y in 0 ..< c.high:
    for x in 0 ..< c.wide:
      let
        i = y * c.wide + x
        dx = float32(x) + 0.5'f32 - float32(c.wide) * 0.5'f32
        dy = float32(y) + 0.5'f32 - float32(c.high) * 0.5'f32
        p = was.blend(dx * k - dy * s + float32(c.wide) * 0.5'f32, dx * s + dy * k + float32(c.high) * 0.5'f32) * keep
      old.px[i] = lighter(p, c.px[i])
func over*(c: var Canvas; old: Canvas) =
  for i in 0 ..< c.wide * c.high: c.px[i] = lighter(c.px[i], old.px[i])

func crush*(c: var Canvas; shades: float32; how: Dither) =
  ## To so many shades a channel, evenly spaced to the eye. Between whole
  ## numbers of shades the steps slide, so a hook can move it.
  const grid = [0'u8, 32, 8, 40, 2, 34, 10, 42, 48, 16, 56, 24, 50, 18, 58, 26,
                12, 44, 4, 36, 14, 46, 6, 38, 60, 28, 52, 20, 62, 30, 54, 22,
                3, 35, 11, 43, 1, 33, 9, 41, 51, 19, 59, 27, 49, 17, 57, 25,
                15, 47, 7, 39, 13, 45, 5, 37, 63, 31, 55, 23, 61, 29, 53, 21]
  let
    steps = most(shades, 2) - 1
    size = 1 / steps
  var owed: array[2, array[MaxCells div 8 + 2, Colour[float32]]]    # this row's, and the next's
  for y in 0 ..< c.high:
    let (here, next) = (y and 1, 1 - (y and 1))
    for v in owed[next].mitems: v = Colour[float32]()
    for x in 0 ..< c.wide:
      let i = y * c.wide + x
      let nudge = (if how == Pattern: (float32(grid[(y and 7) * 8 + (x and 7)]) + 0.5'f32) / 64 else: 0.5'f32)
      template one(ch: untyped) =
        let want = root(unit(c.px[i].ch)) + (if how == Diffused: owed[here][x + 1].ch else: 0'f32)
        let got = unit(floor(want * steps + nudge) * size)
        if how == Diffused:
          let off = want - got
          owed[here][x + 2].ch += off * (7 / 16'f32)
          owed[next][x].ch += off * (3 / 16'f32)
          owed[next][x + 1].ch += off * (5 / 16'f32)
          owed[next][x + 2].ch += off * (1 / 16'f32)
        c.px[i].ch = got * got
      one(r)
      one(g)
      one(b)

func look*(m: Mapping): Look =
  let (s, c) = (wave(m.turn), wave(m.turn + 0.25'f32))
  Look(way: m.way, a: c * m.zoom, b: -s * m.zoom, c: s * m.zoom, d: c * m.zoom, u: m.slide, v: m.lift)

func at*(l: Look; map: LightMap; i: int): tuple[u, v: float32] {.inline.} =
  ## Where light `i` looks. The canvas is 1 by 1 and repeats.
  let (x, y) = case l.way
    of Wrapped: (map.turn[i] - 0.5'f32, map.y[i] - 0.5'f32)
    of Front: (map.x[i], map.y[i] - 0.5'f32)
    of Above: (map.x[i] * Fit, map.z[i] * Fit)
  (x * l.a + y * l.b + 0.5'f32 + l.u, x * l.c + y * l.d + 0.5'f32 + l.v)

func see*(c: Canvas; dots: Dots; u, v: float32): Ink =
  ## The dots over this spot. Where several overlap, they're averaged, so a big
  ## radius blurs rather than burns. Gaps between small ones stay dark.
  let
    x = fract(u) * float32(c.wide) - 0.5'f32
    y = fract(v) * float32(c.high) - 0.5'f32
    r = dots.size
    steep = 1 / (1.02'f32 - most(1 - dots.soft, 0.02'f32))
    same = steep / r
  var total = 0'f32
  for cy in int32(floor(y - r)) + 1 .. int32(floor(y + r)):
    let row = (if cy < 0: cy + c.high.int32 elif cy >= c.high: cy - c.high.int32 else: cy) * c.wide.int32
    for cx in int32(floor(x - r)) + 1 .. int32(floor(x + r)):
      let
        dx = float32(cx) - x
        dy = float32(cy) - y
        far = dx * dx + dy * dy
      if far >= r * r: continue
      let i = row + (if cx < 0: cx + c.wide.int32 elif cx >= c.wide: cx - c.wide.int32 else: cx)
      template px: untyped = c.px[i]
      var mine = r
      if dots.swell > 0:
        mine = r * mix(1'f32, root(px.bright), dots.swell)
      if far >= mine * mine: continue
      # Dividing is slow on the chip, so dots of one size share their divide.
      let w = least(1, (mine - root(far)) * (if dots.swell > 0: steep / mine else: same))
      result = result + px * w
      total += w
  if total > 1: result = result * (1 / total)

func cell*(c: Canvas; u, v: float32): Ink {.inline.} =
  ## Without dots: the square cell under this spot.
  c.px[int(fract(v) * float32(c.high)) * c.wide + int(fract(u) * float32(c.wide))]
func resized*(c: Canvas; wide, high: int): Canvas =
  ## Each new cell is the average of what it covers.
  result.wide = wide
  result.high = high
  let
    (sx, sy) = (float32(c.wide) / float32(wide), float32(c.high) / float32(high))
    share = 1 / (sx * sy)
  for y in 0 ..< high:
    let (y0, y1) = (float32(y) * sy, float32(y + 1) * sy)
    for x in 0 ..< wide:
      let (x0, x1) = (float32(x) * sx, float32(x + 1) * sx)
      var sum: Ink
      for cy in int(y0) .. min(c.high - 1, int(y1)):
        let tall = least(y1, float32(cy + 1)) - most(y0, float32(cy))
        if tall <= 0: continue
        for cx in int(x0) .. min(c.wide - 1, int(x1)):
          let across = least(x1, float32(cx + 1)) - most(x0, float32(cx))
          if across > 0: sum = sum + c.px[cy * c.wide + cx] * (tall * across)
      result.px[y * wide + x] = sum * share
func spotted*(c: Canvas; dots: Dots; wide, high: int): Canvas =
  ## The dots drawn out in full, for when another stage comes after them.
  result.wide = wide
  result.high = high
  for y in 0 ..< high:
    for x in 0 ..< wide:
      result.px[y * wide + x] = c.see(dots, (float32(x) + 0.5'f32) / float32(wide), (float32(y) + 0.5'f32) / float32(high))
