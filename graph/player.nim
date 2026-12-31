## Plays a patch: reads the graph format, checks all of it, then colours the lights. `format.md` says what the bytes
## mean, and `Meaning.hs` what the colours must be.
##
## Memory is asked for in `load` and never afterwards. A patch that passes `load` can't fail later, whatever its numbers
## do.
##
## A sum that is the same for the whole frame is worked out once. The others are worked out for `Lanes` cells or lights at
## a time, one step after another.
{.push raises: [], boundChecks: on, overflowChecks: on, rangeChecks: on.}

type
  Rgba* = object                 ## linear, and already multiplied by its cover, `a`
    r*, g*, b*, a*: float32
  Knob* = object
    name*: string
    start*, low*, high*: float32
    now*: float32                ## where it is. Keep it between low and high
  Refusal* = object              ## why a patch can't be played. An empty `why` means it can
    step*: int                   ## the step to blame, or -1
    why*: string

  Kind = enum
    constant, seconds, knob, each, beside, inside,
    plus, minus, times, divide, larger, size, sign, wave, root, clamp, quantise, pick,
    cells, fill, diffuse, draw, before, lighten, dim, stamp, place, look, over
  Gives = enum aNumber, aGrid, aShape, thePlaces, someLights
  Takes = enum                   ## what one of the things a step holds must be
    nothing, number, grid, gridOrPlaces, shape, gridOrShape, lights, laterGrid,
    fraction, shades, side, shift, part, axis, tint, whichKnob, whichPalette, overlap
  Row = object
    code: int
    gives: Gives
    takes: array[8, Takes]

  Step = object
    kind: Kind
    inside, beside: bool         ## a number that only makes sense in a stamp's colour, or in `fill`
    held: int32                  ## where its things begin in `Player.held`
    wide, high: int16            ## cells in a grid, or how many values a number has: 0 if it's the same everywhere,
                                 ## and lights x 0 if there's one for each light
    store: int16                 ## its colours, or -1
    sums: int16                  ## its first program, or -1
  Op = object                    ## one sum in a program. Its answer goes in the lane of its own place in the program
    step, a, b: int16
  Program = object
    first, count: int32
    gives: array[7, int16]       ## the lanes its answers are in

const
  Lanes = 16
  Boxes = 16                     ## lights are sorted into 16 x 16 boxes, by where they look
  MaxSteps = 4096
  Nearly = 1e-6'f32

func row(code: int; gives: Gives; takes: varargs[Takes]): Row =
  result = Row(code: code, gives: gives)
  for i, t in takes: result.takes[i] = t

const
  table: array[Kind, Row] = [
    constant: row(1, aNumber, fraction),
    seconds: row(2, aNumber),
    knob: row(3, aNumber, whichKnob),
    each: row(4, aNumber, gridOrPlaces, part),
    beside: row(5, aNumber, grid, shift, shift, part),
    inside: row(6, aNumber, axis),
    plus: row(7, aNumber, number, number),
    minus: row(8, aNumber, number, number),
    times: row(9, aNumber, number, number),
    divide: row(10, aNumber, number, number),
    larger: row(11, aNumber, number, number),
    size: row(12, aNumber, number),
    sign: row(13, aNumber, number),
    wave: row(14, aNumber, number),
    root: row(15, aNumber, number),
    clamp: row(16, aNumber, fraction, fraction, number),
    quantise: row(17, aNumber, shades, number),
    pick: row(18, aNumber, whichPalette, tint, number),
    cells: row(32, aGrid, side, side),
    fill: row(33, aGrid, grid, number, number, number, number),
    diffuse: row(34, aGrid, shades, grid),
    draw: row(35, aGrid, side, side, shape),
    before: row(36, aGrid, side, side, laterGrid),
    lighten: row(37, aGrid, grid, grid),
    dim: row(38, aGrid, number, grid),
    stamp: row(39, aShape, overlap, number, number, number, number, number, number, number),
    place: row(40, thePlaces),
    look: row(41, someLights, number, number, gridOrShape),
    over: row(42, someLights, lights, lights)]
  known = block:                 ## the kind for a byte, or -1
    var a: array[256, int8]
    for k in a.mitems: k = -1
    for kind, r in table: a[r.code] = int8(ord(kind))
    a
  passes: array[number .. lights, set[Gives]] = [{aNumber}, {aGrid}, {aGrid, thePlaces}, {aShape}, {aGrid, aShape}, {someLights}]

type
  Batch = object                 ## up to `Lanes` cells or lights, and where each is inside a stamp
    n: int
    who: array[Lanes, int32]
    x, y: array[Lanes, float32]
  Player* = object
    knobs*: seq[Knob]
    ticks: int                   ## how often memory moves on, in a second
    palettes: seq[seq[Rgba]]
    steps: seq[Step]
    held: seq[int32]             ## what every step holds: a step's number, a whole number, or the bits of a fraction
    output: int
    programs: seq[Program]
    ops: seq[Op]
    looping: seq[bool]           ## the steps that a loop's memory depends on
    loops: bool
    same: seq[float64]           ## the sums that are the same for the whole frame. Finer, so that a week of time still fits
    lanes: seq[array[Lanes, float32]]
    stores: seq[seq[Rgba]]
    owed: seq[Rgba]              ## what `diffuse` passes on: two rows
    x, y: seq[float32]           ## the lights' places, -1 to 1
    u, v: seq[float32]           ## where each light looks
    order: seq[int16]            ## the lights, box by box
    boxes: array[Boxes * Boxes + 1, int16]  ## where each box begins in `order`
    remembered: int64            ## the tick that `before` is showing
    clean: bool                  ## nothing has been remembered yet
    exact: int64                 ## the tick that the stores were last worked out at the very start of, or -1
    bytes*: int                  ## the memory it holds

# --- sums --------------------------------------------------------------------------------

func least(a, b: float32): float32 {.inline.} = (if a < b: a else: b)
func most(a, b: float32): float32 {.inline.} = (if a > b: a else: b)
func unit[T](a: T): T {.inline.} =
  ## 0 to 1, and 0 for something that isn't a number.
  if a > 0: (if a < 1: a else: T(1)) else: T(0)
func within(a: float32; top: int): int {.inline.} =
  ## A whole number from 0 to top, whatever `a` is.
  if a > 0: (if a < float32(top): int(a) else: top) else: 0
func nearest[T](a: T): int {.inline.} =
  ## To a whole number, for 0 to 255. Halves go to the even one.
  result = int(a + T(0.5))
  if T(result) - a == T(0.5) and (result and 1) == 1: dec result

func sine[T](turns: T): T {.inline.} =
  ## One wave for each whole turn, within 0.00001.
  const most = T(1e9)
  if not (turns > -most and turns < most): return 0
  var x = turns - T(int32(turns))              # -1 to 1
  if x > T(0.5): x -= 1
  elif x < T(-0.5): x += 1
  if x > T(0.25): x = T(0.5) - x
  elif x < T(-0.25): x = T(-0.5) - x
  let a = x * T(6.283185307179586)
  let s = a * a
  a * (1 + s * (T(-1 / 6) + s * (T(1 / 120) + s * (T(-1 / 5040) + s * T(1 / 362880)))))

func rootOf(a: float32): float32 {.inline.} =
  ## Within 0.00001 of its size. The chip has no fast one.
  if not (a > 1e-30'f32): return 0
  if a > 1e30'f32: return 1e15'f32
  var y = cast[float32](0x5f3759df'i32 - (cast[int32](a) shr 1))
  y = y * (1.5'f32 - 0.5'f32 * a * y * y)
  y = y * (1.5'f32 - 0.5'f32 * a * y * y)
  a * y
func rootOf(a: float64): float64 {.inline.} = float64(rootOf(float32(a)))

func fractionAt(p: Player; s: Step; k: int): float32 {.inline.} = cast[float32](p.held[s.held + k])

func work[n: static int; T](p: Player; s: Step; count: int; a, b: array[n, T]; to: var array[n, T]) {.inline.} =
  ## One sum, for several cells or lights.
  template all(body: untyped) =
    for i {.inject.} in 0 ..< count: to[i] = body
  case s.kind
  of plus: all a[i] + b[i]
  of minus: all a[i] - b[i]
  of times: all a[i] * b[i]
  of divide: all (if b[i] == 0: T(0) else: a[i] / b[i])
  of larger: all (if a[i] > b[i]: a[i] else: b[i])
  of size: all abs(a[i])
  of sign: all (if a[i] > 0: T(1) elif a[i] < 0: T(-1) else: T(0))
  of wave: all sine(a[i])
  of root: all rootOf(a[i])
  of clamp:
    let (low, high) = (T(p.fractionAt(s, 0)), T(p.fractionAt(s, 1)))
    all (if a[i] > low: (if a[i] < high: a[i] else: high) else: low)
  of quantise:
    let top = T(p.held[s.held] - 1)
    let each = 1 / top
    all T(nearest(unit(a[i]) * top)) * each
  of pick:
    let
      colours = addr p.palettes[p.held[s.held]]
      tint = p.held[s.held + 1]
      top = colours[].len - 1
    for i in 0 ..< count:
      let
        at = unit(a[i]) * T(top)
        j = min(top - 1, int(at))
        f = at - T(j)
        (c, d) = (colours[][j], colours[][j + 1])
      template blend(q: untyped): T = T(c.q) * (1 - f) + T(d.q) * f
      to[i] = case tint
        of 2: blend(r)
        of 3: blend(g)
        else: blend(b)
  else: discard

func settle(p: var Player; at: float64; loopsOnly: bool) =
  ## Every sum that's the same for the whole frame.
  for i in 0 ..< p.steps.len:
    let s = p.steps[i]
    if table[s.kind].gives != aNumber or s.wide != 0 or s.inside or (loopsOnly and not p.looping[i]): continue
    case s.kind
    of constant: p.same[i] = float64(p.fractionAt(s, 0))
    of seconds: p.same[i] = at
    of knob: p.same[i] = float64(p.knobs[p.held[s.held]].now)
    else:
      var a, b, to: array[1, float64]
      let first = ord(s.kind == clamp or s.kind == pick) * 2 + ord(s.kind == quantise)
      a[0] = p.same[p.held[s.held + first]]
      if table[s.kind].takes[1] == number: b[0] = p.same[p.held[s.held + 1]]
      p.work(s, 1, a, b, to)
      p.same[i] = to[0]

func run(p: var Player; program: int; batch: Batch) =
  ## Every sum in a program, for one batch.
  let (first, count, n) = (p.programs[program].first, p.programs[program].count, batch.n)
  for k in 0 ..< count:
    let op = p.ops[first + k]
    let s = p.steps[op.step]
    template all(body: untyped) =
      for i {.inject.} in 0 ..< n: p.lanes[k][i] = body
    if s.wide == 0 and not s.inside:
      let v = float32(p.same[op.step])
      all v
      continue
    case s.kind
    of inside:
      if p.held[s.held] == 0: all batch.x[i] else: all batch.y[i]
    of each, beside:
      let
        g = p.steps[p.held[s.held]]
        (across, up) = if s.kind == beside: (p.held[s.held + 1], p.held[s.held + 2]) else: (0'i32, 0'i32)
        part = p.held[s.held + (if s.kind == beside: 3 else: 1)]
        (wide, high) = (int32(g.wide), int32(g.high))
      if g.kind == place:
        if part == 0: all p.x[batch.who[i]] else: all p.y[batch.who[i]]
        continue
      let (perWide, perHigh) = (1 / float32(wide), 1 / float32(high))
      for i in 0 ..< n:
        let (x, y) = (batch.who[i] mod wide + across, batch.who[i] div wide + up)
        p.lanes[k][i] =
          if x < 0 or y < 0 or x >= wide or y >= high: 0'f32
          else:
            case part
            of 0: float32(2 * x + 1) * perWide - 1
            of 1: float32(2 * y + 1) * perHigh - 1
            of 2: p.stores[g.store][y * wide + x].r
            of 3: p.stores[g.store][y * wide + x].g
            else: p.stores[g.store][y * wide + x].b
    else:
      var to: array[Lanes, float32]
      p.work(s, n, p.lanes[op.a], p.lanes[op.b], to)
      p.lanes[k] = to

func colour(p: Player; program, first, lane: int): Rgba {.inline.} =
  ## The colour in four of a program's answers.
  template answer(k: int): float32 = p.lanes[p.programs[program].gives[first + k]][lane]
  let k = answer(3)
  Rgba(r: answer(0) * k, g: answer(1) * k, b: answer(2) * k, a: k)

# --- shapes ------------------------------------------------------------------------------

func box(a: float32): int {.inline.} = within((a + 1) * (Boxes / 2), Boxes - 1)

func sortLights(p: var Player) =
  ## Puts the lights in boxes, so that a row of boxes is one run of `order`.
  for b in p.boxes.mitems: b = 0
  for i in 0 ..< p.u.len: inc p.boxes[box(p.v[i]) * Boxes + box(p.u[i])]
  for b in 1 .. Boxes * Boxes: p.boxes[b] += p.boxes[b - 1]
  for i in countdown(p.u.len - 1, 0):
    let b = box(p.v[i]) * Boxes + box(p.u[i])
    dec p.boxes[b]
    p.order[p.boxes[b]] = int16(i)

func lay(to: var Rgba; c: Rgba; brightest: bool; open: var int) {.inline.} =
  ## Adds a stamp's colour. Stamps come from the top one down.
  if brightest:
    to = Rgba(r: most(to.r, c.r), g: most(to.g, c.g), b: most(to.b, c.b), a: most(to.a, c.a))
  else:
    let left = 1 - to.a
    to.r += left * c.r
    to.g += left * c.g
    to.b += left * c.b
    to.a += left * c.a
    if abs(1 - to.a) < Nearly: dec open

func shapeOn(p: var Player; shape: Step; to: var seq[Rgba]; wide, high: int) =
  ## Colours points from a shape: the middles of a grid's cells, or with a `wide` of 0, wherever the lights look. Each stamp
  ## finds the points it covers.
  let
    brightest = p.held[shape.held] == 0
    many = if shape.wide == 0: 1 elif shape.high == 0: int(shape.wide) else: int(shape.wide) * int(shape.high)
    painted = p.programs[shape.sums].gives[3] < 0          # its colour depends on where in the stamp
  for c in to.mitems: c = Rgba()
  var open = to.len              # points that something underneath could still change
  var hits: Batch
  var hitAt: array[Lanes, int32]

  template paint() =
    p.run(shape.sums + 1, hits)
    for k in 0 ..< hits.n:
      if brightest or abs(1 - to[hitAt[k]].a) >= Nearly: to[hitAt[k]].lay(p.colour(shape.sums + 1, 0, k), brightest, open)
    hits.n = 0

  var last = many
  while last > 0:
    var batch: Batch
    batch.n = min(Lanes, last)
    for k in 0 ..< batch.n: batch.who[k] = int32(last - 1 - k)
    last -= batch.n
    p.run(shape.sums, batch)
    var cx, cy, r: array[Lanes, float32]
    var colours: array[Lanes, Rgba]
    for k in 0 ..< batch.n:
      cx[k] = p.lanes[p.programs[shape.sums].gives[0]][k]
      cy[k] = p.lanes[p.programs[shape.sums].gives[1]][k]
      r[k] = p.lanes[p.programs[shape.sums].gives[2]][k]
      if not painted: colours[k] = p.colour(shape.sums, 3, k)
    for k in 0 ..< batch.n:
      if not (r[k] > 0): continue
      let perR = 1 / r[k]
      template hit(j: int; px, py: float32) =
        let (dx, dy) = ((px - cx[k]) * perR, (py - cy[k]) * perR)
        if dx * dx + dy * dy < 1 and (brightest or abs(1 - to[j].a) >= Nearly):
          if painted:
            (hits.who[hits.n], hits.x[hits.n], hits.y[hits.n], hitAt[hits.n]) = (batch.who[k], dx, dy, int32(j))
            inc hits.n
            if hits.n == Lanes: paint()
          else: to[j].lay(colours[k], brightest, open)
      if wide > 0:
        let (halfWide, halfHigh) = (float32(wide) / 2, float32(high) / 2)
        for y in within((cy[k] - r[k] + 1) * halfHigh - 0.5'f32, high) .. within((cy[k] + r[k] + 1) * halfHigh + 0.5'f32, high - 1):
          for x in within((cx[k] - r[k] + 1) * halfWide - 0.5'f32, wide) .. within((cx[k] + r[k] + 1) * halfWide + 0.5'f32, wide - 1):
            hit(y * wide + x, (float32(x) + 0.5'f32) / halfWide - 1, (float32(y) + 0.5'f32) / halfHigh - 1)
      else:
        let (left, right) = (box(cx[k] - r[k]), box(cx[k] + r[k]))
        for y in box(cy[k] - r[k]) .. box(cy[k] + r[k]):
          for o in p.boxes[y * Boxes + left] ..< p.boxes[y * Boxes + right + 1]:
            let j = int(p.order[o])
            hit(j, p.u[j], p.v[j])
      if open <= 0: return
  if hits.n > 0: paint()

# --- nodes -------------------------------------------------------------------------------

func diffuseInto(p: var Player; levels, wide, high: int; source, to: var seq[Rgba]) =
  ## So many shades, with what's left over passed on to the cells to the right and above.
  let top = float32(levels - 1)
  let perTop = 1 / top
  for c in p.owed.mitems: c = Rgba()
  for y in 0 ..< high:
    let (here, next) = ((y and 1) * wide, (1 - (y and 1)) * wide)
    for x in 0 ..< wide: p.owed[next + x] = Rgba()
    for x in 0 ..< wide:
      template one(q: untyped) =
        let want = source[y * wide + x].q + p.owed[here + x].q
        let got = float32(nearest(unit(want) * top)) * perTop
        let off = (want - got) * (1 / 16)
        to[y * wide + x].q = got
        if x + 1 < wide:
          p.owed[here + x + 1].q += 7 * off
          p.owed[next + x + 1].q += off
        if x > 0: p.owed[next + x - 1].q += 3 * off
        p.owed[next + x].q += 5 * off
      one(r)
      one(g)
      one(b)
      one(a)

iterator batches(count: int): tuple[first: int, batch: Batch] =
  var first = 0
  while first < count:
    var batch: Batch
    batch.n = min(Lanes, count - first)
    for k in 0 ..< batch.n: batch.who[k] = int32(first + k)
    yield (first, batch)
    first += Lanes

func node(p: var Player; i: int) =
  ## Works out one node, from the ones before it.
  let s = p.steps[i]
  if s.store < 0 or s.kind in {cells, before}: return
  var to = move p.stores[s.store]
  template input(k: int): Step = p.steps[p.held[s.held + k]]
  template pixels(k: int): seq[Rgba] = p.stores[input(k).store]
  case s.kind
  of fill:
    for (first, batch) in batches(to.len):
      p.run(s.sums, batch)
      for k in 0 ..< batch.n: to[first + k] = p.colour(s.sums, 0, k)
  of diffuse:
    var source = move pixels(1)
    p.diffuseInto(p.held[s.held], s.wide, s.high, source, to)
    pixels(1) = move source
  of draw: p.shapeOn(input(2), to, s.wide, s.high)
  of lighten:
    for j in 0 ..< to.len:
      let (a, b) = (pixels(0)[j], pixels(1)[j])
      to[j] = Rgba(r: most(a.r, b.r), g: most(a.g, b.g), b: most(a.b, b.b), a: most(a.a, b.a))
  of dim:
    for (first, batch) in batches(to.len):
      p.run(s.sums, batch)
      for k in 0 ..< batch.n:
        let v = p.lanes[p.programs[s.sums].gives[0]][k]
        let c = pixels(1)[first + k]
        to[first + k] = Rgba(r: c.r * v, g: c.g * v, b: c.b * v, a: c.a * v)
  of look:
    for (first, batch) in batches(to.len):
      p.run(s.sums, batch)
      for k in 0 ..< batch.n:
        p.u[first + k] = p.lanes[p.programs[s.sums].gives[0]][k]
        p.v[first + k] = p.lanes[p.programs[s.sums].gives[1]][k]
    let seen = input(2)
    if seen.kind == stamp:
      p.sortLights()
      p.shapeOn(seen, to, 0, 0)
    else:
      for j in 0 ..< to.len:
        to[j] =
          if abs(p.u[j]) < 1 and abs(p.v[j]) < 1:
            pixels(2)[within((p.v[j] + 1) / 2 * float32(seen.high), seen.high - 1) * seen.wide +
                      within((p.u[j] + 1) / 2 * float32(seen.wide), seen.wide - 1)]
          else: Rgba()
  of over:
    for j in 0 ..< to.len:
      let (a, b) = (pixels(0)[j], pixels(1)[j])
      let left = 1 - a.a
      to[j] = Rgba(r: a.r + left * b.r, g: a.g + left * b.g, b: a.b + left * b.b, a: a.a + left * b.a)
  else: discard
  p.stores[s.store] = move to

func nodes(p: var Player; at: float64; loopsOnly: bool) =
  p.settle(at, loopsOnly)
  for i in 0 ..< p.steps.len:
    if p.looping[i] or not loopsOnly: p.node(i)

func remember(p: var Player) =
  ## Moves every `before` on by a tick.
  for s in p.steps:
    if s.kind == before and s.store >= 0:
      for j in 0 ..< p.stores[s.store].len: p.stores[s.store][j] = p.stores[p.steps[p.held[s.held + 2]].store][j]
  inc p.remembered

func forget*(p: var Player) =
  ## Empties every memory.
  for s in p.steps:
    if s.kind == before and s.store >= 0:
      for c in p.stores[s.store].mitems: c = Rgba()
  p.clean = true
  p.exact = -1

func frame*(p: var Player; us: int64) =
  ## Colours the lights as they are this many microseconds in. `us` is 0 or more. Read them with `colours`.
  if p.steps.len == 0: return
  let tick = us * p.ticks div 1_000_000
  if p.loops:
    # `before` shows the tick before this one. Any that no frame landed on are worked out now, up to a second of them.
    if not p.clean and tick <= p.remembered: p.forget()
    if p.clean or tick - 1 - p.remembered > p.ticks:
      p.remembered = tick - 1
      p.clean = false
    while p.remembered < tick - 1:
      if p.exact != p.remembered + 1: p.nodes(float64(p.remembered + 1) / float64(p.ticks), loopsOnly = true)
      p.remember()
  p.nodes(float64(us) / 1e6, loopsOnly = false)
  p.exact = if us * p.ticks mod 1_000_000 == 0: tick else: -1

func colours*(p: Player): lent seq[Rgba] =
  ## What the last frame gave each light. Only for a patch that's loaded.
  p.stores[p.steps[p.output].store]

# --- reading -----------------------------------------------------------------------------

type Reader = object
  at: int
  refusal: Refusal               ## the first thing that was wrong. Nothing after it counts

func refuse(r: var Reader; why: string; step = -1) =
  if r.refusal.why.len == 0: r.refusal = Refusal(step: step, why: why)
func fine(r: Reader): bool {.inline.} = r.refusal.why.len == 0

func byte(r: var Reader; data: openArray[byte]): int =
  if r.at >= data.len: r.refuse("it ends too soon")
  else:
    result = int(data[r.at])
    inc r.at

func whole(r: var Reader; data: openArray[byte]; most: int): int =
  var shift = 0
  while r.fine:
    let b = r.byte(data)
    result = result or (b and 127) shl shift
    if result > most or shift > 21: r.refuse("a number is too big")
    if b < 128: break
    shift += 7
  if not r.fine: result = 0

func real(r: var Reader; data: openArray[byte]): int32 =
  ## A fraction's bits.
  var bits = 0'u32
  for k in 0 .. 3: bits = bits or uint32(r.byte(data)) shl (8 * k)
  if (bits and 0x7f800000'u32) == 0x7f800000'u32:
    r.refuse("a number isn't finite")
    return 0
  cast[int32](bits)

func isText(s: string): bool =
  ## Whether it's UTF-8.
  var i = 0
  while i < s.len:
    let b = ord(s[i])
    let more = if b < 0x80: 0 elif b in 0xc2 .. 0xdf: 1 elif b in 0xe0 .. 0xef: 2 elif b in 0xf0 .. 0xf4: 3 else: -1
    if more < 0 or i + more >= s.len: return false
    for k in 1 .. more:
      if (ord(s[i + k]) and 0xc0) != 0x80: return false
    if more >= 2:                # not the long way round, not half of a pair, not past the last one
      let next = ord(s[i + 1])
      if (b == 0xe0 and next < 0xa0) or (b == 0xed and next > 0x9f) or (b == 0xf0 and next < 0x90) or (b == 0xf4 and next > 0x8f):
        return false
    i += more + 1
  true

func readStep(p: var Player; r: var Reader; data: openArray[byte]; i, count: int) =
  let code = r.byte(data)
  if known[code] < 0:
    r.refuse("this kind of step isn't known here", i)
    return
  var s = Step(kind: Kind(known[code]), held: int32(p.held.len), store: -1, sums: -1)
  for t in table[s.kind].takes:
    if t == nothing: break
    if not r.fine: return
    template between(low, high: int): int32 =
      let n = r.whole(data, MaxSteps)
      if n < low or n > high: r.refuse("a whole number is out of range", i)
      int32(n)
    let v = case t
      of nothing: 0'i32
      of number .. lights:
        let j = i - r.whole(data, MaxSteps)
        if j < 0 or j >= i: r.refuse("it uses a step that isn't before it", i)
        elif table[p.steps[j].kind].gives notin passes[t]: r.refuse("it uses the wrong kind of step", i)
        int32(j)
      of laterGrid:
        let j = i + r.whole(data, MaxSteps)
        if j <= i or j >= count: r.refuse("its loop doesn't close", i)
        int32(j)
      of fraction: r.real(data)
      of shades: between(2, 256)
      of side: between(1, 255)
      of shift:
        let n = r.whole(data, 16)
        int32(if (n and 1) == 1: -(n div 2) - 1 else: n div 2)
      of axis, overlap: between(0, 1)
      of part: between(0, 4)
      of tint: between(2, 4)
      of whichKnob: between(0, p.knobs.len - 1)
      of whichPalette: between(0, p.palettes.len - 1)
    p.held.add v
  if r.fine: p.steps.add s

func meet(p: Player; r: var Reader; s: var Step; i: int; others: Slice[int]) =
  ## Makes a step's spread fit the numbers it uses.
  for k in others:
    let o = p.steps[p.held[s.held + k]]
    if o.wide != 0:
      if s.wide != 0 and (s.wide != o.wide or s.high != o.high): r.refuse("it mixes grids of different sizes", i)
      (s.wide, s.high) = (o.wide, o.high)
    s.inside = s.inside or o.inside
    s.beside = s.beside or o.beside

func spread(p: var Player; r: var Reader; i: int) =
  ## Works out how many values a step has, and refuses what its kind alone doesn't.
  var s = p.steps[i]
  template hold(k: int): int = int(p.held[s.held + k])
  template sized(o: Step) = (s.wide, s.high) = (o.wide, o.high)
  const notInside = "only a stamp's colour can use a place inside it"
  const notBeside = "only fill can look at the cells round one"
  case s.kind
  of each, beside:
    let g = p.steps[hold(0)]
    sized(g)
    s.beside = s.kind == beside
    if g.kind == place and hold(1) > 1: r.refuse("a light's place has no colour", i)
  of inside: s.inside = true
  of plus, minus, times, divide, larger: p.meet(r, s, i, 0 .. 1)
  of size, sign, wave, root: p.meet(r, s, i, 0 .. 0)
  of quantise: p.meet(r, s, i, 1 .. 1)
  of clamp:
    p.meet(r, s, i, 2 .. 2)
    if p.fractionAt(s, 0) > p.fractionAt(s, 1): r.refuse("its lowest is above its highest", i)
  of pick: p.meet(r, s, i, 2 .. 2)
  of cells, draw, before: (s.wide, s.high) = (int16(hold(0)), int16(hold(1)))
  of fill:
    sized(p.steps[hold(0)])
    p.meet(r, s, i, 1 .. 4)
    if s.inside: r.refuse(notInside, i)
    s.beside = false
  of diffuse: sized(p.steps[hold(1)])
  of lighten:
    sized(p.steps[hold(0)])
    p.meet(r, s, i, 1 .. 1)
  of dim:
    sized(p.steps[hold(1)])
    p.meet(r, s, i, 0 .. 0)
    if s.inside: r.refuse(notInside, i)
    if s.beside: r.refuse(notBeside, i)
  of stamp:
    p.meet(r, s, i, 1 .. 3)
    if s.inside: r.refuse(notInside, i)
    p.meet(r, s, i, 4 .. 7)
    s.inside = false
    if s.beside: r.refuse(notBeside, i)
  of place: (s.wide, s.high) = (int16(p.x.len), 0'i16)
  of look:
    (s.wide, s.high) = (int16(p.x.len), 0'i16)
    p.meet(r, s, i, 0 .. 1)
    if s.inside: r.refuse(notInside, i)
    if s.beside: r.refuse(notBeside, i)
  of over, constant, seconds, knob: discard
  p.steps[i] = s

func addProgram(p: var Player; r: var Reader; lane: var seq[int16]; s: Step; wanted: Slice[int]; room: int) =
  ## The sums that some of a node's numbers need, in order.
  var highest = 0
  for k in wanted:
    lane[p.held[s.held + k]] = 0
    highest = max(highest, p.held[s.held + k])
  template same(o: Step): bool = o.wide == 0 and not o.inside
  template eachInput(o: Step; body: untyped) =
    for q in 0 .. 2:
      if table[o.kind].takes[q] == number:
        let j {.inject.} = p.held[o.held + q]
        body
  for i in countdown(highest, 0):
    if lane[i] >= 0 and table[p.steps[i].kind].gives == aNumber and not same(p.steps[i]):
      eachInput(p.steps[i]): lane[j] = 0
  let first = p.ops.len
  for i in 0 .. highest:
    if lane[i] < 0: continue
    var op = Op(step: int16(i))
    if not same(p.steps[i]):
      var got = 0
      eachInput(p.steps[i]):
        if got == 0: op.a = lane[j] else: op.b = lane[j]
        inc got
    lane[i] = int16(p.ops.len - first)
    p.ops.add op
    if p.ops.len * sizeof(Op) > room:
      r.refuse("it needs more memory than there is")
      break
  var program = Program(first: int32(first), count: int32(p.ops.len - first))
  for g in program.gives.mitems: g = -1
  var at = 0
  for k in wanted:
    program.gives[at] = lane[p.held[s.held + k]]
    inc at
  p.programs.add program
  for i in 0 .. highest: lane[i] = -1

func prepare(p: var Player; r: var Reader; room: int) =
  ## Finds what each node needs, and asks for the memory.
  let count = p.steps.len
  var readFrom, looped = newSeq[bool](count)
  readFrom[p.output] = true
  p.looping = newSeq[bool](count)
  for i, s in p.steps:
    for k, t in table[s.kind].takes:
      if t in {grid, gridOrPlaces, lights, laterGrid, gridOrShape}:
        let colours = case s.kind
          of each: p.held[s.held + 1] > 1
          of beside: p.held[s.held + 3] > 1
          of fill: false
          else: true
        if colours: readFrom[p.held[s.held + k]] = true
    if s.kind == before:
      p.loops = true
      p.looping[p.held[s.held + 2]] = true
  for i in countdown(count - 1, 0):
    if p.looping[i]:
      for k, t in table[p.steps[i].kind].takes:
        if t in number .. lights: p.looping[p.held[p.steps[i].held + k]] = true

  var lane = newSeq[int16](count)
  for l in lane.mitems: l = -1
  var bytes, stores, widest = 0
  for i in 0 ..< count:
    let s = p.steps[i]
    if not r.fine: return
    if table[s.kind].gives in {aGrid, someLights} and readFrom[i]:
      p.steps[i].store = int16(stores)
      inc stores
      bytes += sizeof(Rgba) * (if table[s.kind].gives == someLights: p.x.len else: int(s.wide) * int(s.high))
    if s.kind == diffuse: widest = max(widest, s.wide)
    p.steps[i].sums = int16(p.programs.len)
    case s.kind
    of fill: p.addProgram(r, lane, s, 1 .. 4, room)
    of dim: p.addProgram(r, lane, s, 0 .. 0, room)
    of look: p.addProgram(r, lane, s, 0 .. 1, room)
    of stamp:
      var painted = false
      for k in 4 .. 7: painted = painted or p.steps[p.held[s.held + k]].inside
      if painted:
        p.addProgram(r, lane, s, 1 .. 3, room)
        p.addProgram(r, lane, s, 4 .. 7, room)
      else: p.addProgram(r, lane, s, 1 .. 7, room)
    else: p.steps[i].sums = -1
  var longest = 0
  for q in p.programs: longest = max(longest, q.count)
  bytes += longest * sizeof(p.lanes[0]) + 2 * widest * sizeof(Rgba) + p.x.len * (4 * sizeof(float32) + sizeof(int16)) +
    count * (sizeof(Step) + sizeof(float64) + sizeof(bool)) + p.held.len * sizeof(int32) +
    p.programs.len * sizeof(Program) + p.ops.len * sizeof(Op) + sizeof(Player)
  if bytes > room: r.refuse("it needs more memory than there is")
  if not r.fine: return
  p.bytes = bytes
  p.lanes = newSeq[array[Lanes, float32]](longest)
  p.same = newSeq[float64](count)
  p.owed = newSeq[Rgba](2 * widest)
  p.u = newSeq[float32](p.x.len)
  p.v = newSeq[float32](p.x.len)
  p.order = newSeq[int16](p.x.len)
  p.stores = newSeq[seq[Rgba]](stores)
  for i, s in p.steps:
    if s.store >= 0:
      p.stores[s.store] = newSeq[Rgba](if table[s.kind].gives == someLights: p.x.len else: int(s.wide) * int(s.high))
  p.forget()

func load*(p: var Player; data: openArray[byte]; x, y: openArray[float32]; room: int): Refusal =
  ## Reads a patch for lights at these places, using no more than about `room` bytes. If it's refused, `p` stays as it was.
  if x.len != y.len or x.len notin 1 .. int(high(int16)): return Refusal(step: -1, why: "there must be 1 to 32,767 lights")
  var
    r: Reader
    new = Player(x: @x, y: @y)
  const start = [0x50, 0x54, 0x43, 0x48]      # PTCH
  for b in start:
    if r.byte(data) != b: r.refuse("this isn't a patch")
  if r.byte(data) != 1: r.refuse("this version can't be read")
  new.ticks = r.byte(data)
  if new.ticks == 0: r.refuse("it never ticks")
  for _ in 1 .. r.whole(data, 64):
    var k: Knob
    for _ in 1 .. r.whole(data, 64): k.name.add char(r.byte(data))
    k.start = cast[float32](r.real(data))
    k.low = cast[float32](r.real(data))
    k.high = cast[float32](r.real(data))
    k.now = k.start
    if not (k.low <= k.start and k.start <= k.high): r.refuse("a knob starts outside its range")
    if not k.name.isText: r.refuse("a knob's name isn't UTF-8")
    if not r.fine: return r.refusal
    new.knobs.add k
  for _ in 1 .. r.whole(data, 32):
    var colours: seq[Rgba]
    for _ in 1 .. r.whole(data, 32):
      var c: Rgba
      c.r = cast[float32](r.real(data))
      c.g = cast[float32](r.real(data))
      c.b = cast[float32](r.real(data))
      colours.add c
    if colours.len < 2: r.refuse("a palette needs two colours")
    if not r.fine: return r.refusal
    new.palettes.add colours
  let count = r.whole(data, MaxSteps)
  for i in 0 ..< count:
    new.readStep(r, data, i, count)
    if r.fine: new.spread(r, i)
    if not r.fine: return r.refusal
  new.output = r.whole(data, MaxSteps)
  if new.output >= new.steps.len or table[new.steps[new.output].kind].gives != someLights: r.refuse("its output isn't lights")
  if r.fine and r.at != data.len: r.refuse("there's more after the end")
  for i, s in new.steps:
    if s.kind == before:
      let g = new.steps[new.held[s.held + 2]]
      if table[g.kind].gives != aGrid or g.wide != s.wide or g.high != s.high: r.refuse("its loop comes back a different size", i)
  if r.fine: new.prepare(r, room)
  if r.fine: p = move new
  r.refusal
