## A spiral drawn as short straight pieces and as arcs of circles, to count what each costs on an emulated ESP32, and how
## far off it is. After `make build/lights.txt`: animation/bench/run.sh graph/spirals.nim
##
## Neither spiral has a formula for where it is, only for which way it heads at each length. So a frame walks along it, a
## piece at a time, as a board would have to if the spiral moved.
import std/[math, strutils]

type
  Spiral = enum cornu = "cornu spiral, 4 turns", log = "log spiral, 3 turns"
  Kind = enum straight = "straight pieces", arcs = "arcs"
  Piece = object
    x, y: float32                ## the middle of it
    dx, dy: float32              ## which way it heads there
    half: float32                ## half its length
    bend: float32                ## how fast it turns: 0 is straight
    wide, high: float32          ## how far it goes from its middle

const
  n = static(staticRead("build/lights.txt").strip.countLines)
  places = static:
    var a: array[n, array[2, float32]]
    let numbers = staticRead("build/lights.txt").splitWhitespace
    for i, v in numbers: a[i div 2][i mod 2] = float32(v.parseFloat)
    a
  Boxes = 16
  Half = 0.05'f32                ## half the width of the stroke
  Soft = 0.03'f32
  Far = Half + Soft / 2

var
  first: array[Boxes * Boxes + 1, int16]
  who: array[n, int16]
  nearest, along: array[n, float32]            ## how far each light is from the curve, and how far along it that is
  right: array[n, float32]
  pieces: array[1024, Piece]

proc cycles(): uint32 {.importc: "esp_cpu_get_cycle_count", header: "esp_cpu.h".}
proc nops() {.inline.} =
  {.emit: "for (int i = 0; i < 100; i++) __asm__ volatile(\"nop;nop;nop;nop;nop;nop;nop;nop;nop;nop\");".}

func box(a: float32): int = max(0, min(Boxes - 1, int((a + 1) * (Boxes / 2))))

proc sortLights() =
  for b in first.mitems: b = 0
  for p in places: inc first[box(p[1]) * Boxes + box(p[0])]
  for b in 1 .. Boxes * Boxes: first[b] += first[b - 1]
  for i in countdown(n - 1, 0):
    let b = box(places[i][1]) * Boxes + box(places[i][0])
    dec first[b]
    who[first[b]] = int16(i)

proc walk(s: Spiral; kind: Kind; count: int) =
  ## Turns a bit, steps a bit. The spiral fits the canvas, near enough.
  var
    x, y: float32
    at = if s == cornu: -2'f32 else: 0.06'f32
    grow = if s == cornu: 0'f32 else: exp(ln(30'f32) / float32(count)) - 1
  let size = if s == cornu: 0.95'f32 else: 0.72'f32
  for i in 0 ..< count:
    let
      long = if s == cornu: 4'f32 / float32(count) else: at * grow
      middle = at + long / 2
      (heading, bend) =
        if s == cornu: (float32(PI) * middle * middle, 2 * float32(PI) * middle)
        else: (ln(middle) / 0.18'f32, 1 / (0.18'f32 * middle))
      (dx, dy) = (cos(heading), sin(heading))
      turn = bend * long / 2
      step = long * (1 - turn * turn / 6 * (1 - turn * turn / 20))    # an arc's ends are closer than it's long
      rise = bend * long * long / 8 * (1 - turn * turn / 12)          # and its middle is to one side of them
      (px, py) = (x + dx * step / 2, y + dy * step / 2)
    pieces[i] =
      if kind == straight:
        Piece(x: px * size, y: py * size, dx: dx, dy: dy, half: step * size / 2,
              wide: abs(dx) * step * size / 2 + Far, high: abs(dy) * step * size / 2 + Far)
      else:
        Piece(x: (px + dy * rise) * size, y: (py - dx * rise) * size, dx: dx, dy: dy, half: long * size / 2 * (1 + turn * turn / 3 * (1 + turn * turn * 0.4'f32)),
              bend: bend / size, wide: abs(dx) * step * size / 2 + abs(rise) * size + Far, high: abs(dy) * step * size / 2 + abs(rise) * size + Far)
    x += dx * step
    y += dy * step
    at += long

proc visit(kind: Kind; count: int): int =
  ## Every piece finds the lights near it. Gives how many it looked at.
  for d in nearest.mitems: d = Far
  for i in 0 ..< count:
    let p = pieces[i]
    let (left, last) = (box(p.x - p.wide), box(p.x + p.wide))
    for row in box(p.y - p.high) .. box(p.y + p.high):
      for o in first[row * Boxes + left] ..< first[row * Boxes + last + 1]:
        inc result
        let
          j = who[o]
          (qx, qy) = (places[j][0] - p.x, places[j][1] - p.y)
          u = qx * p.dx + qy * p.dy            # how far along, and how far to the left
          v = qy * p.dx - qx * p.dy
        if kind == straight:
          let over = max(0'f32, abs(u) - p.half)
          let far2 = over * over + v * v
          if far2 < nearest[j] * nearest[j]:
            nearest[j] = sqrt(far2)
            along[j] = float32(i) + u / p.half
        else:
          if abs(u) > (1 - p.bend * v) * p.half + 0.0001'f32: continue     # past its ends
          let g = p.bend * (u * u + v * v) - 2 * v
          if abs(g) > 2.5'f32 * nearest[j] + abs(p.bend) * nearest[j] * nearest[j]: continue
          let far = abs(g) / (1 + sqrt(max(0'f32, 1 + p.bend * g)))
          if far < nearest[j]:
            nearest[j] = far
            along[j] = float32(i) + u / p.half

  if kind == arcs:                             # arcs meet with no gaps, so only the two ends need rounding off
    for (i, side) in [(0, -1'f32), (count - 1, 1'f32)]:
      let
        p = pieces[i]
        across = p.half / (1 + p.bend * p.bend * p.half * p.half / 3) * side
        rise = p.bend * across * across / 2
        (x, y) = (p.x + p.dx * across - p.dy * rise, p.y + p.dy * across + p.dx * rise)
      for row in box(y - Far) .. box(y + Far):
        for o in first[row * Boxes + box(x - Far)] ..< first[row * Boxes + box(x + Far) + 1]:
          let j = who[o]
          let (qx, qy) = (places[j][0] - x, places[j][1] - y)
          let far2 = qx * qx + qy * qy
          if far2 < nearest[j] * nearest[j]: nearest[j] = sqrt(far2)

func cover(d: float32): float32 = max(0'f32, min(1'f32, (Half - d) / Soft + 0.5'f32))

proc NimMain() {.importc, cdecl.}
proc app_main() {.exportc, cdecl.} =
  NimMain()
  let start = cycles()
  for _ in 1 .. 4: nops()
  let unit = (cycles() - start) div 4          # 1,200 instructions
  template thousands(body: untyped): uint64 =
    let t = cycles()
    body
    uint64(cycles() - t) * 1200 div unit div 1000
  sortLights()
  for s in Spiral:
    s.walk(straight, 1024)
    discard straight.visit(1024)
    right = nearest
    var lit = 0
    for d in right:
      if cover(d) > 0.001'f32: inc lit
    echo "BENCH ", s, ": ", lit, " lights lit"
    for (kind, count) in [(straight, 16), (straight, 64), (straight, 128), (straight, 256), (arcs, 16), (arcs, 32), (arcs, 48), (arcs, 64), (arcs, 1024)]:
      var looked = 0
      let walking = thousands: s.walk(kind, count)
      let visiting = thousands: looked = kind.visit(count)
      var wrong = 0
      var worst = 0'f32
      for i, d in nearest:
        let off = abs(cover(d) - cover(right[i])) * 255
        worst = max(worst, off)
        if off > 4: inc wrong
      echo "BENCH ", s, ", ", count, " ", kind, ": ", walking, " + ", visiting, " thousand, ", looked, " looks, worst ", int(worst + 0.5), " of 255, ", wrong, " lights off by over 4"
  echo "BENCH done"
