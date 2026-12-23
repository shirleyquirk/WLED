## Which light is where, and who is next to whom, for lights in any places
## round a tree: from the sliders (tree.nim) or measured (survey.nim).
##
## A few neighbouring lights can share a pixel, here called a cell. Cells are
## numbered from the top down, so whatever is above one is always done first.
import std/[algorithm, math]
import dreambox, dither, scenes

type
  Spot* = object                  # where a light is
    on*: bool                     # on the tree, not hanging down the trunk
    turn*: float                  # turns round the tree, 0 = facing the front
    down*: float                  # 0 = the top, 1 = the bottom
    radius*: float                # 1 = the widest
  Lay* = object
    spots*: seq[Spot]             # of each light, in the order they're wired
    cellOf*: seq[int]             # or Off
    cells*: seq[Spot]
    shape*: Shape
    broad*: float                 # the widest radius, for a tree 1 high
    turns*: float                 # how many times string goes round, in all
  Rim* = enum
    ## What the lights see past the edge of the picture.
    Mirrored = "mirror"           # its reflection, so there's no seam
    Tiled = "tile"                # the picture again
    Nothing = "nothing"           # the dark
  Mapping* = object
    ## How a picture is laid on the tree.
    above*: bool                  # laid over it like a disc, or wrapped round it
    zoom*: float                  # 2 = the picture twice as big
    stretch*: float               # 2 = and twice as wide for its height
    edge*: Rim
    right*, down*: float          # shift, in pictures
    open*: float                  # from above: 0 = as seen, 1 = the middle spread out
    spun*: float                  # turns the picture has been rotated

func apart(a, b: float): float =
  ## Turns between two directions, at most half.
  abs(a - b - round(a - b))

func initLay*(spots: seq[Spot]; strings: openArray[int]; clump: int; broad: float): Lay =
  result.spots = spots
  result.broad = broad
  result.cellOf = newSeq[int](spots.len)
  type Piece = object
    spot: Spot
    first, count, strand: int
    before, after: int            # along the string, as pieces
  var
    pieces: seq[Piece]
    start = 0
  for s, count in strings:
    var i = start
    while i < start + count:
      if not spots[i].on:
        inc i
        continue
      var n = 0
      while n < clump and i + n < start + count and spots[i + n].on: inc n
      let joined = pieces.len > 0 and pieces[^1].strand == s and pieces[^1].first + pieces[^1].count == i
      if joined and n * 2 < clump: pieces[^1].count += n      # too few for a pixel of their own
      else:
        if joined: pieces[^1].after = pieces.len
        pieces.add Piece(first: i, count: n, strand: s, after: Off,
                         before: if joined: pieces.high else: Off)
      i += n
    start += count
  if pieces.len == 0: return
  for p in pieces.mitems:
    p.spot = spots[p.first + p.count div 2]
    if p.count mod 2 == 0:
      let other = spots[p.first + p.count div 2 - 1]
      p.spot.turn = (p.spot.turn + other.turn) / 2
      p.spot.down = (p.spot.down + other.down) / 2
      p.spot.radius = (p.spot.radius + other.radius) / 2
    if p.after != Off:
      result.turns += abs(spots[pieces[p.after].first].turn - spots[p.first].turn)

  func gap(a, b: Spot): float =
    ## Between two places, for a tree 1 high.
    let (ra, rb) = (a.radius * broad, b.radius * broad)
    let flat = ra * ra + rb * rb - 2 * ra * rb * cos(2 * PI * (a.turn - b.turn))
    sqrt(max(0.0, flat) + (a.down - b.down) * (a.down - b.down))
  var long = 0.0                                    # from one cell to the next
  for p in pieces:
    if p.after != Off: long += gap(p.spot, pieces[p.after].spot)
  long /= max(1, pieces.len - strings.len).float
  # Where one string stops near another's end, carry on across.
  for a in 0 ..< pieces.len:
    for b in a + 1 ..< pieces.len:
      if pieces[a].strand == pieces[b].strand or gap(pieces[a].spot, pieces[b].spot) > 2.5 * long: continue
      for (p, q) in [(a, b), (b, a)]:
        discard q
        if pieces[p].before != Off and pieces[p].after != Off: break
        if p == b:                                  # both have a free end
          if pieces[a].after == Off: pieces[a].after = b else: pieces[a].before = b
          if pieces[b].after == Off: pieces[b].after = a else: pieces[b].before = a

  var order: seq[int]
  for i in 0 ..< pieces.len: order.add i
  order.sort(proc(a, b: int): int = cmp(pieces[a].spot.down, pieces[b].spot.down))
  var cell = newSeq[int](pieces.len)
  for c, p in order: cell[p] = c
  for i in 0 ..< spots.len: result.cellOf[i] = Off
  for c, i in order:
    let p = pieces[i]
    result.cells.add p.spot
    for k in p.first ..< p.first + p.count: result.cellOf[k] = c
    var sides: array[2, int] = [Off, Off]
    if p.before != Off: sides[0] = cell[p.before]
    if p.after != Off: sides[1] = cell[p.after]
    if sides[0] == Off or (sides[1] != Off and sides[1] < sides[0]): swap(sides[0], sides[1])
    var (left, right) = (sides[0], sides[1])
    if left > c:                                    # `left` must be done already
      right = left
      left = Off
    # The nearest above and below that aren't just further along the string.
    var
      up, low = Off
      near: array[2, float] = [Inf, Inf]
    for j, q in pieces:
      let
        fall = q.spot.down - p.spot.down
        aside = apart(p.spot.turn, q.spot.turn) * 2 * PI * (p.spot.radius + q.spot.radius) / 2 * broad
      if j == i or abs(fall) < 0.02 or aside > 0.6 * long + 0.01: continue
      if q.strand == p.strand and abs(q.spot.turn - p.spot.turn) < 0.5: continue
      let
        way = ord(fall > 0)
        far = abs(fall) + aside / 2
      if far < near[way] and far < 0.3:
        near[way] = far
        if way == 0: up = cell[j] else: low = cell[j]
    let
      facing = p.spot.turn - floor(p.spot.turn)
      along = pow(max(0.0, p.spot.down), 0.8)
    result.shape.add(
      x = int(facing * 2 * PI * p.spot.radius * broad / max(long, 1e-6)),
      y = int(along * max(1.0, result.turns)),
      zone = min(3, int(4 * along)) * 4 + int(4 * facing + 0.5) mod 4,
      left = left, right = right, above = up, below = low)

func fold(v: float): float =
  ## Past an edge the picture carries on as its own reflection.
  let t = abs(v) - 2 * floor(abs(v) / 2)
  if t > 1: 2 - t else: t

func sample(pic: Picture; u, v: float; edge: Rim): float =
  ## Brightness at 0..1 across and down, blended from the nearest four.
  func along(at: float; most: int): float =
    (if edge == Tiled: at - floor(at) else: fold(at)) * (most - 1).float
  if edge == Nothing and (min(u, v) < 0 or max(u, v) > 1): return 0
  let
    x = along(u, pic.w)
    y = along(v, pic.h)
    (x0, y0) = (int(x), int(y))
    (x1, y1) = (min(pic.w - 1, x0 + 1), min(pic.h - 1, y0 + 1))
    (fx, fy) = (x - x0.float, y - y0.float)
  (pic[x0, y0] * (1 - fx) + pic[x1, y0] * fx) * (1 - fy) +
    (pic[x0, y1] * (1 - fx) + pic[x1, y1] * fx) * fy

func place(lay: Lay; spot: Spot; m: Mapping; w, h: float): (float, float) =
  ## Where in a picture of this size a light looks, 0..1 across and down. From
  ## above, the tip is the middle of the picture and the front of the tree is its
  ## bottom edge. Wrapped, the picture covers the front, and the back is past its
  ## edge. A mirrored one is the same on both sides, so there is no seam.
  let angle = 2 * PI * (spot.turn + m.spun)
  if m.above:
    let
      far = pow(max(spot.radius, 1e-3), 1 - m.open) * pow(max(spot.down, 1e-4), 0.4 * m.open) / 2 / m.zoom
      side = min(w, h)                               # keep circles round
      x = far * sin(angle) * side / w / m.stretch
      y = far * cos(angle) * side / h
    (0.5 + x - m.right, 0.5 + y - m.down)
  else:
    let round = if m.edge == Mirrored: arcsin(sin(angle)) else: arctan2(sin(angle), cos(angle))
    (0.5 + round / PI / m.zoom / m.stretch - m.right, 0.5 + (spot.down - 0.5) / m.zoom - m.down)

func cover*(lay: Lay; pic: Picture; m: Mapping; dst: var Light) =
  ## Each cell's brightness, from a picture.
  for i, spot in lay.cells:
    if m.above:
      let (x, y) = lay.place(spot, m, pic.w.float, pic.h.float)
      dst[i] = pic.sample(x, y, m.edge)
    else:
      # Turns are far apart, so each light stands for the height around it.
      var sum = 0.0
      for step in -2 .. 2:
        var part = spot
        part.down = clamp(spot.down + step.float / 5 / max(1.0, lay.turns), 0.0, 1.0)
        let (x, y) = lay.place(part, m, pic.w.float, pic.h.float)
        sum += pic.sample(x, y, m.edge)
      dst[i] = sum / 5

type Sight* = object
  ## What one light sees of a grid of soft dots: the four around it.
  at*: (float, float)             # where it looks, 0..1 across and down, or past the edge
  dot*: array[4, int]             # or Off, all four, for a dark light
  share*: array[4, float]         # adding up to 1, or less where the picture ends

func between*(at: float; most: int; soft: float; edge: Rim): (int, int, float) =
  ## The two dots either side of a place 0..1 along a row of them, and how far
  ## it is from one to the other. `soft` is how much of the way is spent fading:
  ## 1 = all of it.
  let
    x = if edge == Tiled: (at - floor(at)) * most.float - 0.5
        else: clamp(fold(at) * most.float - 0.5, 0.0, most.float - 1)
    first = int(floor(x))
    second = if edge == Tiled: (first + 1) mod most else: min(most - 1, first + 1)
  ((first + most) mod most, second, clamp((x - first.float - 0.5) / max(soft, 0.02) + 0.5, 0.0, 1.0))

func within*(at: float; most: int; edge: Rim): float =
  ## 0 where there's no picture, fading in over one dot.
  if edge == Nothing: clamp(min(at, 1 - at) * most.float + 0.5, 0.0, 1.0) else: 1.0

func sights*(lay: Lay; m: Mapping; w, h: int; soft: float): seq[Sight] =
  ## For dreaming on a square grid and then laying that on the tree.
  for spot in lay.spots:
    if not spot.on:
      result.add Sight(dot: [Off, Off, Off, Off])
      continue
    let
      (u, v) = lay.place(spot, m, w.float, h.float)
      (x0, x1, fx) = between(u, w, soft, m.edge)
      (y0, y1, fy) = between(v, h, soft, m.edge)
      here = within(u, w, m.edge) * within(v, h, m.edge)
    result.add Sight(at: (u, v), dot: [y0 * w + x0, y0 * w + x1, y1 * w + x0, y1 * w + x1],
                     share: [here * (1 - fx) * (1 - fy), here * fx * (1 - fy), here * (1 - fx) * fy, here * fx * fy])

func nearest*(l: Sight): int =
  ## For a player that can't blend.
  if l.share[0] + l.share[1] + l.share[2] + l.share[3] < 0.5: return Off
  var best = 0
  for k in 1 .. 3:
    if l.share[k] > l.share[best]: best = k
  l.dot[best]
