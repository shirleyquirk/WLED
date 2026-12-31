## A layer of circles, one for each cell of a picture, laid on top of each other. Worked out in several ways, to count
## what each costs on an emulated ESP32: animation/bench/run.sh graph/dots.nim
import core, tree

type
  Dot = object
    radius: float32                            ## in cells: 0.5 just touches the next
    r, g, b: float32
  Way = enum
    tryAll = "try every circle"
    lazy = "only near, each circle worked out at every visit"
    kept = "only near, every circle worked out once"
    asked = "only near, a circle worked out when first asked for"
    drawn = "drawn on a 48 x 48 canvas, then read"

const
  map = static(treeMap(staticRead(treeFile)))  # stays in flash
  MaxCells = 48 * 48
  Canvas = 48

var
  dots: array[MaxCells, Dot]
  known: array[MaxCells, bool]
  canvas: array[Canvas * Canvas, Colour[float32]]

proc cycles(): uint32 {.importc: "esp_cpu_get_cycle_count", header: "esp_cpu.h".}
proc nops() {.inline.} =
  {.emit: "for (int i = 0; i < 100; i++) __asm__ volatile(\"nop;nop;nop;nop;nop;nop;nop;nop;nop;nop\");".}

func dot(i, wide: int; seconds, spread: float32): Dot =
  ## The picture at a cell, and how wide that makes its circle.
  let
    x = (2 * float32(i mod wide) + 1) / float32(wide) - 1
    y = (2 * float32(i div wide) + 1) / float32(wide) - 1
    t = seconds * 0.2'f32
  result.r = 0.5'f32 + 0.5'f32 * wave(t + x)
  result.g = 0.5'f32 + 0.5'f32 * wave(t + y + 0.3'f32)
  result.b = 0.5'f32 + 0.5'f32 * wave(t + 0.6'f32 - x * y)
  result.radius = 0.5'f32 * spread * (0.4'f32 + 0.6'f32 * most(result.r, most(result.g, result.b)))

func lay(under: var Colour[float32]; d: Dot; away2: float32) {.inline.} =
  ## Puts a circle on top, fading out over the last quarter of its radius.
  if away2 >= d.radius * d.radius: return
  let k = least(1, (d.radius - root(away2)) * 4 / d.radius)
  under.r = d.r * k + under.r * (1 - k)
  under.g = d.g * k + under.g * (1 - k)
  under.b = d.b * k + under.b * (1 - k)

proc shade(way: Way; u, v: float32; wide: int; seconds, spread, reach: float32): Colour[float32] =
  ## The colour at a point, given in cells.
  let
    all = way == tryAll
    left = if all: 0 else: max(0, int(floor(u - reach - 0.5'f32)) + 1)
    right = if all: wide - 1 else: min(wide - 1, int(floor(u + reach - 0.5'f32)))
    low = if all: 0 else: max(0, int(floor(v - reach - 0.5'f32)) + 1)
    high = if all: wide - 1 else: min(wide - 1, int(floor(v + reach - 0.5'f32)))
  for y in low .. high:
    let dy = v - float32(y) - 0.5'f32
    for x in left .. right:
      let
        dx = u - float32(x) - 0.5'f32
        i = y * wide + x
      if way == lazy:
        result.lay(dot(i, wide, seconds, spread), dx * dx + dy * dy)
      else:
        if way == asked and not known[i]:
          dots[i] = dot(i, wide, seconds, spread)
          known[i] = true
        result.lay(dots[i], dx * dx + dy * dy)

proc draw(wide: int; spread: float32) =
  ## Every circle onto the canvas, over whatever pixels it covers.
  let size = float32(Canvas) / float32(wide)
  for p in canvas.mitems: p = Colour[float32]()
  for i in 0 ..< wide * wide:
    let
      d = dots[i]
      (cu, cv) = ((float32(i mod wide) + 0.5'f32) * size, (float32(i div wide) + 0.5'f32) * size)
      far = d.radius * size
    for y in max(0, int(floor(cv - far - 0.5'f32)) + 1) .. min(Canvas - 1, int(floor(cv + far - 0.5'f32))):
      let dy = (float32(y) + 0.5'f32 - cv) / size
      for x in max(0, int(floor(cu - far - 0.5'f32)) + 1) .. min(Canvas - 1, int(floor(cu + far - 0.5'f32))):
        let dx = (float32(x) + 0.5'f32 - cu) / size
        canvas[y * Canvas + x].lay(d, dx * dx + dy * dy)

proc frame(way: Way; wide: int; seconds, spread: float32; lights: var openArray[Colour[float32]]) =
  if way == asked:
    for k in 0 ..< wide * wide: known[k] = false
  if way in {tryAll, kept, drawn}:
    for i in 0 ..< wide * wide: dots[i] = dot(i, wide, seconds, spread)
  if way == drawn: draw(wide, spread)
  let half = 0.5'f32 * float32(wide)
  for i in 0 ..< map.n:                        # seen from above, and shrunk to fit
    let (u, v) = ((map.x[i] * 0.88'f32 * 2 + 1) * half, (map.z[i] * 0.88'f32 * 2 + 1) * half)
    lights[i] =
      if way == drawn:
        let (x, y) = (int(u * Canvas / float32(wide)), int(v * Canvas / float32(wide)))
        if x in 0 ..< Canvas and y in 0 ..< Canvas: canvas[y * Canvas + x] else: Colour[float32]()
      else: shade(way, u, v, wide, seconds, spread, 0.5'f32 * spread)

var right, got: array[1000, Colour[float32]]

proc NimMain() {.importc, cdecl.}
proc app_main() {.exportc, cdecl.} =
  NimMain()
  let start = cycles()
  for _ in 1 .. 4: nops()
  let unit = (cycles() - start) div 4          # 1,200 instructions
  for wide in [12, 48]:
    for spread in [1'f32, 2, 3, 5]:
      for way in Way:
        if way == drawn and wide == 48: continue
        if way == tryAll and wide == 48: continue
        let t = cycles()
        way.frame(wide, 3, spread, got)
        let took = uint64(cycles() - t) * 1200 div unit div 1000
        var off = 0
        if way == (if wide == 12: tryAll else: lazy): right = got
        for i in 0 ..< map.n:
          if got[i] != right[i]: inc off
        echo "BENCH ", wide, " wide, spread ", spread, ", ", way, ": ", took, " thousand, ", off, " lights differ"
  echo "BENCH done"
