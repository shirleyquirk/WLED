## Dream box: watch a video, count what each pixel does given its
## surroundings, then roll weighted dice from the counts, forever.
##
##   watch:  box.learn(old, new); swap(old, new)                # each video frame
##   dream:  box.dream(old, new, live, mix, dice); swap(old, new)
##
## `old` and `new` are two different frames of the same shape. The shape can be
## anything: a panel, or a string of lights round a tree (see tree.nim).
##
## This file is the whole algorithm. It imports nothing and does no I/O.
## Counting is all integers. The dice and the thermostat use doubles, but only
## + - * /, so every target gives the same dream. In hardware those two are
## the parts that need a fixed-point format.

type
  Real* = (when defined(float32only): float32 else: float)   # for small processors
  Frame* = seq[uint8]           # grey levels 0 ..< levels, one per cell
  Shape* = object
    ## Who is next to whom. Cells are done in order, so number them such that
    ## `left` and `above` always come earlier.
    left*, right*, above*, below*: seq[int]   # a cell, or Off
    zone*: seq[int]                           # 0..15: roughly where it is
    x*, y*: seq[int]                          # for patterned dithers only
  Dice* = object
    state: uint32

const
  Off* = -1                     # no neighbour that way
  CellBits = 3
  Row = 1 shl CellBits          # counters per context, one per grey level
  Edge* = Row - 1               # the spare code: a neighbour off the panel
  MaxLevels* = Edge

  # Every context is the low bits of one key, so forgetting the least useful
  # neighbour is just dropping the top bits.
  Zones = 4                     # 4x4 grid: a rough sense of place
  Bits = [19, 15, 9, 3]         # how much of the key each context keeps
  Need = [4, 4, 4, 1]           # sightings before that context is trusted
  Base = block:                 # one memory holds all four tables, end to end
    var base: array[Bits.len + 1, int]
    for i, bits in Bits: base[i + 1] = base[i] + 1 shl bits
    base

  SlowestRate: Real = 0.002           # the remembered brightness never stops learning
  Settle*: Real = 0.2                 # how fast the dream's own brightness is tracked
  Tiny: Real = 0.002                  # keeps the thermostat finite for unseen levels

type
  Shares* = array[MaxLevels, Real]        # one number per grey level
  Weights* = array[MaxLevels, int]        # how often each level came next
  Context = array[Bits.len, int]          # where in `count` each context starts
  Box* = ref object
    shape: Shape
    levels*: range[2 .. MaxLevels]
    seen*: int                            # frames watched
    count: array[Base[Bits.len] * Row, uint16]
    target: Shares                        # brightness it remembers
    now: Shares                           # brightness of the dream in progress

# --- shapes and dice ---

func add*(s: var Shape; x, y, zone, left, right, above, below: int) =
  s.x.add x
  s.y.add y
  s.zone.add zone
  s.left.add left
  s.right.add right
  s.above.add above
  s.below.add below

func len*(s: Shape): int = s.zone.len

func beside*(side: seq[int]; cell: int): int =
  ## Neighbours of neighbours: `s.left.beside(s.below[i])`.
  if cell == Off: Off else: side[cell]

func panel*(w, h: int): Shape =
  for y in 0 ..< h:
    for x in 0 ..< w:
      let i = y * w + x
      result.add(
        x, y, zone = (y * Zones div h) * Zones + x * Zones div w,
        left = if x > 0: i - 1 else: Off,
        right = if x < w - 1: i + 1 else: Off,
        above = if y > 0: i - w else: Off,
        below = if y < h - 1: i + w else: Off)

func initDice*(seed: uint32): Dice = Dice(state: if seed == 0: 1'u32 else: seed)

func roll*(d: var Dice): Real =
  ## 0 <= roll < 1: the top 24 bits of xorshift32. (Taking the top bits also
  ## sidesteps Nim's JS backend, whose uint32 xor can come out negative.)
  d.state = d.state xor (d.state shl 13)
  d.state = d.state xor (d.state shr 17)
  d.state = d.state xor (d.state shl 5)
  Real(d.state shr 8) / 16777216.0

func noise*(f: var Frame; d: var Dice; levels: int) =
  for c in f.mitems: c = uint8(int(d.roll * Real(levels)))

# --- the box ---

proc newBox*(shape: Shape; levels: range[2 .. MaxLevels] = MaxLevels): Box =
  result = Box(shape: shape, levels: levels)
  for v in 0 ..< levels: result.now[v] = Real(1) / Real(levels)

func at(f: Frame; cell: int): int {.inline.} =
  if cell == Off: Edge else: f[cell].int

func key*(me, below, left, above, right, zone: int): int {.inline.} =
  ## What a cell sees, packed into one number, most useful first. That order is
  ## a judgement by eye, not a measurement.
  me or below shl 3 or left shl 6 or above shl 9 or right shl 12 or zone shl 15

func look(s: Shape; old, new: Frame; cell: int): int {.inline.} =
  ## `old` is the last frame. `new` is this one, finished only as far as this
  ## cell, so it can see the neighbours to the left and above.
  let
    me = old[cell].int
    below = old.at(s.below[cell])
    left = new.at(s.left[cell])
    above = new.at(s.above[cell])
    right = old.at(s.right[cell])
  key(me, below, left, above, right, s.zone[cell])

func low*(key, table: int): int {.inline.} =
  ## The part of a key that each table goes by.
  key and (1 shl Bits[table] - 1)

func find(ctx: var Context; key: int) =
  for i in 0 ..< Bits.len: ctx[i] = (Base[i] + key.low(i)) * Row

func ease*(shares: var Shares; tally: Shares; cells: int; rate: Real) =
  ## Move each level's share of the lights towards this frame's.
  for v, share in shares.mpairs: share += rate * (tally[v] / Real(cells) - share)

proc learn*(box: Box; old, new: Frame) =
  inc box.seen
  var
    ctx: Context
    tally: Shares
  for cell, level in new:
    let v = level.int
    tally[v] += 1
    ctx.find(look(box.shape, old, new, cell))
    for row in ctx:
      if box.count[row + v] == high(uint16):     # full: halve the lot, keep the odds
        for q in 0 ..< box.levels:
          box.count[row + q] = box.count[row + q] shr 1
      inc box.count[row + v]
  box.target.ease(tally, new.len, max(Real(1) / Real(box.seen), SlowestRate))

func recall(box: Box; ctx: Context): int =
  ## The most specific memory with enough sightings behind it.
  for i, row in ctx:
    result = row
    var total = 0
    for v in 0 ..< box.levels: total += box.count[row + v].int
    if total >= Need[i]: return

func pick*(weights: Weights; heat: Shares; levels: int; d: var Dice): int =
  ## Roll a level, weighted by how often it was seen and by the thermostat.
  var total: Real = 0
  for v in 0 ..< levels: total += Real(weights[v]) * heat[v]
  if total == 0: return 0
  var left = d.roll * total
  while result < levels - 1:
    let weight = Real(weights[result]) * heat[result]
    if left < weight: return
    left -= weight
    inc result

func thermostat*(target, now: Shares; levels: int): Shares =
  ## The dream feeds on itself, so small errors grow: without this the fire
  ## fills the panel and then dies. Favour the levels the dream is short of,
  ## and hold back those it has too many of.
  for v in 0 ..< levels: result[v] = (target[v] + Tiny) / (now[v] + Tiny)

proc dream*(box: Box; old: Frame; new: var Frame; live: Frame; mix: Real;
            d: var Dice) =
  ## `mix` is the share of cells taken from the live video: 0 = cable out.
  let heat = thermostat(box.target, box.now, box.levels)
  var
    ctx: Context
    tally: Shares
  for cell in 0 ..< new.len:
    var v: int
    if mix > 0 and d.roll < mix:
      v = live[cell].int
    else:
      ctx.find(look(box.shape, old, new, cell))
      let row = box.recall(ctx)
      var weights: Weights
      for q in 0 ..< box.levels: weights[q] = box.count[row + q].int
      v = weights.pick(heat, box.levels, d)
    new[cell] = v.uint8
    tally[v] += 1
  box.now.ease(tally, new.len, Settle)

# --- for making a smaller copy: see seed.nim ---

const Tables* = Bits.len

func rows*(box: Box; table: int): int = 1 shl Bits[table]
func remembered*(box: Box): Shares = box.target
func weight*(box: Box; table, key, level: int): int =
  box.count[(Base[table] + key) * Row + level].int
func sightings*(box: Box; table, key: int): int =
  for v in 0 ..< box.levels: result += box.weight(table, key, v)
