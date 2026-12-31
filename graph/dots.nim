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
    front = "only near, from the top down, stopping where nothing below shows"
    frontAsked = "the same, and a circle worked out when first asked for"
    turned = "each circle finds its lights"
    turnedFront = "each circle finds its lights, from the top down"
  Sizes = enum
    even = "all much the same size"
    oneHuge = "one huge, the rest just touching"
    allHuge = "all huge"

const
  map = static(treeMap(staticRead(treeFile)))  # stays in flash
  MaxCells = 48 * 48
  Canvas = 48
  Boxes = 16                                   # lights are sorted into 16 x 16 boxes, by where they look

var
  dots: array[MaxCells, Dot]
  known: array[MaxCells, bool]
  canvas: array[Canvas * Canvas, Colour[float32]]
  first: array[Boxes * Boxes + 1, int32]       ## where each box's lights begin
  who: array[MaxLights, int32]                 ## which light, box by box
  atU, atV: array[MaxLights, float32]          ## where those look, in the same order
  left: array[MaxLights, float32]              ## how much of what's below still shows
  sizes: Sizes

proc cycles(): uint32 {.importc: "esp_cpu_get_cycle_count", header: "esp_cpu.h".}
proc nops() {.inline.} =
  {.emit: "for (int i = 0; i < 100; i++) __asm__ volatile(\"nop;nop;nop;nop;nop;nop;nop;nop;nop;nop\");".}

proc dot(i, wide: int; seconds, spread: float32): Dot =
  ## The picture at a cell, and how wide that makes its circle.
  let
    x = (2 * float32(i mod wide) + 1) / float32(wide) - 1
    y = (2 * float32(i div wide) + 1) / float32(wide) - 1
    t = seconds * 0.2'f32
  result.r = 0.5'f32 + 0.5'f32 * wave(t + x)
  result.g = 0.5'f32 + 0.5'f32 * wave(t + y + 0.3'f32)
  result.b = 0.5'f32 + 0.5'f32 * wave(t + 0.6'f32 - x * y)
  result.radius =
    if sizes == allHuge or (sizes == oneHuge and i == wide * wide div 2): float32(wide)
    else: 0.5'f32 * spread * (0.4'f32 + 0.6'f32 * most(result.r, most(result.g, result.b)))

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

proc shadeFront(u, v: float32; wide: int; reach: float32; ask: static bool; seconds, spread: float32): Colour[float32] =
  ## The same colour, from the top circle down.
  var left = 1'f32
  for y in countdown(min(wide - 1, int(floor(v + reach - 0.5'f32))), max(0, int(floor(v - reach - 0.5'f32)) + 1)):
    let dy = v - float32(y) - 0.5'f32
    for x in countdown(min(wide - 1, int(floor(u + reach - 0.5'f32))), max(0, int(floor(u - reach - 0.5'f32)) + 1)):
      let
        dx = u - float32(x) - 0.5'f32
        i = y * wide + x
        away2 = dx * dx + dy * dy
      when ask:
        if not known[i]:
          dots[i] = dot(i, wide, seconds, spread)
          known[i] = true
      let d = dots[i]
      if away2 >= d.radius * d.radius: continue
      let k = least(1, (d.radius - root(away2)) * 4 / d.radius)
      result.r += left * k * d.r
      result.g += left * k * d.g
      result.b += left * k * d.b
      left *= 1 - k
      if left == 0: return

proc sortLights(u, v: openArray[float32]; wide: int) =
  ## Puts the lights in boxes, so that a row of boxes is one run of lights.
  let scale = float32(Boxes) / float32(wide)
  template box(i: int): int =
    max(0, min(Boxes - 1, int(v[i] * scale))) * Boxes + max(0, min(Boxes - 1, int(u[i] * scale)))
  for f in first.mitems: f = 0
  for i in 0 ..< map.n: inc first[box(i) + 1]
  for b in 1 .. Boxes * Boxes: first[b] += first[b - 1]
  var next {.global.}: array[Boxes * Boxes + 1, int32]
  next = first
  for i in 0 ..< map.n:
    let j = next[box(i)]
    inc next[box(i)]
    who[j] = int32(i)
    atU[j] = u[i]
    atV[j] = v[i]

proc turn(wide: int; fromTop: static bool; lights: var openArray[Colour[float32]]) =
  ## Every circle looks for the lights it covers. Nothing needs to know the widest circle, or where circles may sit.
  let scale = float32(Boxes) / float32(wide)
  for i in 0 ..< map.n:
    lights[i] = Colour[float32]()
    when fromTop: left[i] = 1
  var showing = map.n                          # lights that something underneath could still change
  for n in 0 ..< wide * wide:
    if showing == 0: break
    let
      i = when fromTop: wide * wide - 1 - n else: n
      d = dots[i]
      (cu, cv) = (float32(i mod wide) + 0.5'f32, float32(i div wide) + 0.5'f32)
      (x0, x1) = (max(0, int(floor((cu - d.radius) * scale))), min(Boxes - 1, int(floor((cu + d.radius) * scale))))
      (reach2, fade) = (d.radius * d.radius, 4 / d.radius)
    for y in max(0, int(floor((cv - d.radius) * scale))) .. min(Boxes - 1, int(floor((cv + d.radius) * scale))):
      for j in first[y * Boxes + x0] ..< first[y * Boxes + x1 + 1]:
        when fromTop:
          if left[j] == 0: continue
        let away2 = (atU[j] - cu) * (atU[j] - cu) + (atV[j] - cv) * (atV[j] - cv)
        if away2 >= reach2: continue
        let k = least(1, (d.radius - root(away2)) * fade)
        when fromTop:
          let w = who[j]
          lights[w].r += left[j] * k * d.r
          lights[w].g += left[j] * k * d.g
          lights[w].b += left[j] * k * d.b
          left[j] *= 1 - k
          if left[j] == 0: dec showing
        else:
          lights[who[j]].lay(d, away2)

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
  if way in {asked, frontAsked}:
    for k in 0 ..< wide * wide: known[k] = false
  if way notin {lazy, asked, frontAsked}:
    for i in 0 ..< wide * wide: dots[i] = dot(i, wide, seconds, spread)
  if way == drawn: draw(wide, spread)
  var reach = 0.5'f32 * spread
  if way == front:                             # the widest there is in this frame
    reach = 0
    for i in 0 ..< wide * wide: reach = most(reach, dots[i].radius)
  elif sizes != even: reach = float32(wide)
  let half = 0.5'f32 * float32(wide)
  var us {.global.}, vs {.global.}: array[MaxLights, float32]
  for i in 0 ..< map.n:                        # seen from above, and shrunk to fit
    us[i] = (map.x[i] * 0.88'f32 * 2 + 1) * half
    vs[i] = (map.z[i] * 0.88'f32 * 2 + 1) * half
  if way in {turned, turnedFront}:
    sortLights(us, vs, wide)
    if way == turned: turn(wide, false, lights) else: turn(wide, true, lights)
    return
  for i in 0 ..< map.n:
    let (u, v) = (us[i], vs[i])
    lights[i] =
      if way == drawn:
        let (x, y) = (int(u * Canvas / float32(wide)), int(v * Canvas / float32(wide)))
        if x in 0 ..< Canvas and y in 0 ..< Canvas: canvas[y * Canvas + x] else: Colour[float32]()
      elif way == front: shadeFront(u, v, wide, reach, false, seconds, spread)
      elif way == frontAsked: shadeFront(u, v, wide, reach, true, seconds, spread)
      else: shade(way, u, v, wide, seconds, spread, reach)

var right, got: array[1000, Colour[float32]]

proc NimMain() {.importc, cdecl.}
proc app_main() {.exportc, cdecl.} =
  NimMain()
  let start = cycles()
  for _ in 1 .. 4: nops()
  let unit = (cycles() - start) div 4          # 1,200 instructions
  template off(p, q: Colour[float32]): bool = max(abs(p.r - q.r), max(abs(p.g - q.g), abs(p.b - q.b))) > 0.5'f32 / 255
  for (wide, spread, how) in [(12, 1'f32, even), (12, 2'f32, even), (12, 3'f32, even), (12, 5'f32, even), (48, 1'f32, even),
      (48, 2'f32, even), (48, 3'f32, even), (48, 5'f32, even), (12, 1'f32, oneHuge), (12, 1'f32, allHuge)]:
    sizes = how
    for way in Way:
      if wide == 48 and way in {tryAll, drawn}: continue
      if how != even and way in {lazy, drawn}: continue
      let t = cycles()
      way.frame(wide, 3, spread, got)
      let took = uint64(cycles() - t) * 1200 div unit div 1000
      if way == (if wide == 12: tryAll else: lazy): right = got
      var wrong = 0
      for i in 0 ..< map.n:
        if off(got[i], right[i]): inc wrong
      echo "BENCH ", wide, " wide, spread ", spread, ", ", how, ", ", way, ": ", took, " thousand, ", wrong, " lights differ"
  echo "BENCH done"
