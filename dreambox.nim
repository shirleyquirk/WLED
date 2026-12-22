## Dream box: watch a video, count what each pixel does given its
## surroundings, then roll weighted dice from the counts, forever.
##
##   watch:  box.learn(old, new); swap(old, new)                # each video frame
##   dream:  box.dream(old, new, live, mix, dice); swap(old, new)
##
## `old` and `new` are two different grids of the same size.
##
## This file is the whole algorithm. It imports nothing and does no I/O.
## Counting is all integers. The dice and the thermostat use doubles, but only
## + - * /, so every target gives the same dream. In hardware those two are
## the parts that need a fixed-point format.

type
  Grid*[T] = object
    w*, h*: int
    cells*: seq[T]
  Frame* = Grid[uint8]          # grey levels 0 ..< levels
  Dice* = object
    state: uint32

const
  CellBits = 3
  Row = 1 shl CellBits          # counters per context, one per grey level
  Edge = Row - 1                # the spare code: a neighbour off the panel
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

  SlowestRate = 0.002           # the remembered brightness never stops learning
  Settle = 0.2                  # how fast the dream's own brightness is tracked
  Tiny = 0.002                  # keeps the thermostat finite for unseen levels

type
  Shares = array[MaxLevels, float]        # one number per grey level
  Context = array[Bits.len, int]          # where in `count` each context starts
  Box* = ref object
    levels*: range[2 .. MaxLevels]
    seen*: int                            # frames watched
    count: array[Base[Bits.len] * Row, uint16]
    target: Shares                        # brightness it remembers
    now: Shares                           # brightness of the dream in progress

# --- grids and dice ---

func initGrid*[T](w, h: int): Grid[T] =
  Grid[T](w: w, h: h, cells: newSeq[T](w * h))

template `[]`*[T](g: Grid[T]; x, y: int): T = g.cells[y * g.w + x]
template `[]=`*[T](g: var Grid[T]; x, y: int; v: T) = g.cells[y * g.w + x] = v

func initDice*(seed: uint32): Dice = Dice(state: if seed == 0: 1'u32 else: seed)

func roll*(d: var Dice): float =
  ## 0 <= roll < 1: the top 24 bits of xorshift32. (Taking the top bits also
  ## sidesteps Nim's JS backend, whose uint32 xor can come out negative.)
  d.state = d.state xor (d.state shl 13)
  d.state = d.state xor (d.state shr 17)
  d.state = d.state xor (d.state shl 5)
  float(d.state shr 8) / 16777216.0

func noise*(f: var Frame; d: var Dice; levels: int) =
  for c in f.cells.mitems: c = uint8(int(d.roll * levels.float))

# --- the box ---

proc newBox*(levels: range[2 .. MaxLevels] = MaxLevels): Box =
  result = Box(levels: levels)
  for v in 0 ..< levels: result.now[v] = 1 / levels

func at(f: Frame; x, y: int): int {.inline.} =
  if x < 0 or y < 0 or x >= f.w or y >= f.h: Edge else: f[x, y].int

func look(ctx: var Context; old, new: Frame; x, y: int) =
  ## `old` is the last frame. `new` is this one, finished only to the left
  ## and above, which is why everything runs in raster order. The order of the
  ## key, most useful first, is a judgement by eye, not a measurement.
  let
    me = old.at(x, y)
    below = old.at(x, y + 1)
    left = new.at(x - 1, y)
    above = new.at(x, y - 1)
    right = old.at(x + 1, y)
    zone = (y * Zones div old.h) * Zones + x * Zones div old.w
    key = me or below shl 3 or left shl 6 or above shl 9 or right shl 12 or zone shl 15
  for i, bits in Bits:
    ctx[i] = (Base[i] + (key and (1 shl bits - 1))) * Row

func ease(shares: var Shares; tally: Shares; pixels: int; rate: float) =
  ## Move each level's share of the panel towards this frame's.
  for v, share in shares.mpairs: share += rate * (tally[v] / pixels.float - share)

proc learn*(box: Box; old, new: Frame) =
  inc box.seen
  var
    ctx: Context
    tally: Shares
  for y in 0 ..< new.h:
    for x in 0 ..< new.w:
      let v = new[x, y].int
      tally[v] += 1
      ctx.look(old, new, x, y)
      for row in ctx:
        if box.count[row + v] == high(uint16):   # full: halve the lot, keep the odds
          for q in 0 ..< box.levels:
            box.count[row + q] = box.count[row + q] shr 1
        inc box.count[row + v]
  box.target.ease(tally, new.cells.len, max(1 / box.seen, SlowestRate))

func recall(box: Box; ctx: Context): int =
  ## The most specific memory with enough sightings behind it.
  for i, row in ctx:
    result = row
    var total = 0
    for v in 0 ..< box.levels: total += box.count[row + v].int
    if total >= Need[i]: return

func pick(box: Box; row: int; heat: Shares; d: var Dice): int =
  ## Roll a level, weighted by how often it was seen and by the thermostat.
  var total = 0.0
  for v in 0 ..< box.levels: total += box.count[row + v].float * heat[v]
  if total == 0: return 0
  var left = d.roll * total
  while result < box.levels - 1:
    let weight = box.count[row + result].float * heat[result]
    if left < weight: return
    left -= weight
    inc result

func thermostat(box: Box): Shares =
  ## The dream feeds on itself, so small errors grow: without this the fire
  ## fills the panel and then dies. Favour the levels the dream is short of,
  ## and hold back those it has too many of.
  for v in 0 ..< box.levels:
    result[v] = (box.target[v] + Tiny) / (box.now[v] + Tiny)

proc dream*(box: Box; old: Frame; new: var Frame; live: Frame; mix: float;
            d: var Dice) =
  ## `mix` is the share of pixels taken from the live video: 0 = cable out.
  let heat = box.thermostat
  var
    ctx: Context
    tally: Shares
  for y in 0 ..< new.h:
    for x in 0 ..< new.w:
      var v: int
      if mix > 0 and d.roll < mix:
        v = live[x, y].int
      else:
        ctx.look(old, new, x, y)
        v = box.pick(box.recall(ctx), heat, d)
      new[x, y] = v.uint8
      tally[v] += 1
  box.now.ease(tally, new.cells.len, Settle)
