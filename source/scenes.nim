## Two synthetic things to watch, drawn for a 64-wide panel and scaled to fit.
import std/math
import dreambox

type
  Picture* = object             # brightness 0..1 on a rectangle
    w*, h*: int
    cells*: seq[float]
  Scene* = enum
    Fire = "fire", Sea = "sea"
  Spark = object
    x, y, life: float
  Show* = object
    scene: Scene
    t: int
    sparks: seq[Spark]

func initPicture*(w, h: int): Picture =
  Picture(w: w, h: h, cells: newSeq[float](w * h))

template `[]`*(p: Picture; x, y: int): float = p.cells[y * p.w + x]
template `[]=`*(p: var Picture; x, y: int; v: float) = p.cells[y * p.w + x] = v

func initShow*(scene: Scene): Show =
  Show(scene: scene, sparks: newSeq[Spark](if scene == Fire: 330 else: 0))

func fire(show: var Show; f: var Picture; d: var Dice) =
  let
    k = f.w / 64
    reach = max(1, int(2 * k + 0.5))
  for c in f.cells.mitems: c = 0
  for s in show.sparks.mitems:
    if s.life <= 0:
      s = Spark(x: 32 + (d.roll + d.roll + d.roll - 1.5) * 24, y: 39, life: 0.3 + d.roll * 0.9)
    s.y -= 0.5 + 0.5 * s.life
    s.x += 0.66 * sin(s.y * 0.35 + show.t.float * 0.13 + s.x * 0.1) + (32 - s.x) * 0.02
    s.life -= 0.03
    if s.life <= 0: continue
    for dy in -reach .. reach:
      for dx in -reach .. reach:
        let (x, y) = (int(s.x * k) + dx, int(s.y * k) + dy)
        if x >= 0 and y >= 0 and x < f.w and y < f.h:
          f[x, y] = min(1.0, f[x, y] + s.life * 0.32 * exp(-float(dx * dx + dy * dy) / (2 * k * k)))

func sea(show: Show; f: var Picture; d: var Dice) =
  let g = 64 / f.w
  for c in f.cells.mitems: c = 1
  for m in 0 .. 4:                               # five swells
    let
      kx = 0.12 + 0.09 * m.float
      ky = 0.35 * sin(m.float * 2.1 + 1)
      drift = float(m * m) - show.t.float * 0.3 * sqrt(hypot(kx, ky))
      (cx, sx) = (cos(kx * g), sin(kx * g))
    for y in 0 ..< f.h:
      let a = ky * g * y.float + drift
      var (s, c) = (sin(a), cos(a))
      for x in 0 ..< f.w:                        # step the sine along the row
        f[x, y] = f[x, y] + 0.45 * s
        (s, c) = (s * cx + c * sx, c * cx - s * sx)
  for c in f.cells.mitems: c = max(0.0, min(1.0, (c + (d.roll - 0.5) * 0.2) * 3 / 7))

func next*(show: var Show; f: var Picture; d: var Dice) =
  inc show.t
  case show.scene
  of Fire: show.fire(f, d)
  of Sea: show.sea(f, d)
