## Finds where every light is, from a video of them blinking their own numbers.
##
## One light in six blinks at a time, so those lit are far apart. Each number is
## eight bits and a parity bit, and each bit is shown twice: as it is, then the
## other way round. The difference between the two is light on a dark ground
## wherever a light is, in a lit room too, and its sign is the bit.
import std/algorithm
import packets

const
  Lots* = 6                       # lights that take turns
  Digits* = 9
  States* = Lots * Digits * 2     # pictures in one round, then a pause in the dark
  Hold* = 16                      # how long each shows, in 1/100 s
  Pause* = 110

type
  Seen* = object                  # a light in the video
    light*: int
    x*, y*, glow*: float
  Finder* = object
    w*, h*: int
    lights: int
    pairs: seq[seq[int]]          # this lot's differences, one picture a digit
    first: seq[int]               # the picture waiting for its opposite
    best: seq[Seen]               # for each light, glow 0 = not seen

func number(light: int): int =
  ## The digits it blinks: eight bits, and one that makes their count even.
  result = light div Lots
  var odd = 0
  for b in 0 .. 7: odd = odd xor (result shr b and 1)
  result = result or odd shl 8

func lit*(light, state: int): bool =
  let pair = state div 2
  light mod Lots == pair div Digits and
    (number(light) shr (pair mod Digits) and 1) == (state and 1)

func pattern*(lights: int; level: uint8): (seq[Bytes], seq[int]) =
  ## Pictures and how long each shows. The dark comes first.
  result = (@[newSeq[uint8](lights * 3)], @[Pause])
  for state in 0 ..< States:
    var rgb = newSeq[uint8](lights * 3)
    for i in 0 ..< lights:
      if i.lit(state):
        for c in 0 .. 2: rgb[i * 3 + c] = level
    result[0].add rgb
    result[1].add Hold

func glows*(small: seq[Bytes]): seq[float] =
  ## How much light there is in each frame beyond the room's own, from tiny
  ## copies of them. The phone turns its exposure up in the dark, so compare
  ## each frame with the room as it looks at that exposure.
  if small.len == 0: return
  let size = small[0].len
  var room = small[0]
  for f in small:
    for i in 0 ..< size: room[i] = min(room[i], f[i])
  for f in small:
    var ratios: seq[float]
    for i in countup(0, size - 1, 3): ratios.add (f[i].float + 4) / (room[i].float + 4)
    ratios.sort
    let gain = ratios[ratios.len div 2]
    var sum = 0.0
    for i in 0 ..< size: sum += max(0.0, f[i].float - gain * (room[i].float + 4) - 2)
    result.add sum

func rounds*(times, glow: seq[float]): seq[(float, float)] =
  ## When each whole round starts and ends, given how much light there was in
  ## each frame of the video. In between is the dark.
  if times.len < 10: return
  let order = glow.sorted
  let
    low = order[order.len div 50]
    cut = low + 0.4 * (order[order.len div 2] - low)
  func crossing(i: int): float =                    # between frames i - 1 and i
    let (a, b) = (glow[i - 1], glow[i])
    times[i - 1] + (times[i] - times[i - 1]) * (cut - a) / (if b == a: 1.0 else: b - a)
  var
    began = -1.0                                    # this round
    fell = -1.0                                     # this dark
    dark = glow[0] < cut
  for i in 1 ..< times.len:
    let now = glow[i] < cut
    if now and not dark: fell = crossing(i)
    if dark and not now:
      let rose = crossing(i)
      if fell < 0 or rose - fell > Pause / 200:     # not just a flicker
        if began >= 0 and fell > began: result.add (began, fell)
        began = rose
    dark = now
  # A last round counts if the dark after it has begun in earnest.
  if dark and began >= 0 and fell > began and times[^1] - fell > Pause / 200: result.add (began, fell)
  let want = States * Hold / 100
  var good: seq[(float, float)]
  for (a, b) in result:
    if abs((b - a) / want - 1) < 0.12: good.add (a, b)
  good

func initFinder*(w, h, lights: int): Finder =
  Finder(w: w, h: h, lights: lights, best: newSeq[Seen](lights))

func search(f: var Finder; lot: int) =
  ## Every light of this lot is one bright spot, in all its pictures alike.
  let (w, h) = (f.w, f.h)
  var total, soft = newSeq[int](w * h)
  for d in f.pairs:
    for i, v in d: total[i] += abs(v)
  for y in 1 ..< h - 1:
    for x in 1 ..< w - 1:
      let i = y * w + x
      soft[i] = 4 * total[i] + 2 * (total[i - 1] + total[i + 1] + total[i - w] + total[i + w]) +
        total[i - w - 1] + total[i - w + 1] + total[i + w - 1] + total[i + w + 1]
  # The typical noise, from a histogram.
  var tally = newSeq[int](4096)
  for v in soft: inc tally[min(4095, v shr 3)]
  var (sum, middle) = (0, 0)
  while sum < w * h div 2:
    sum += tally[middle]
    inc middle
  let floor = max(middle * 8 * 3, 16 * Digits * 6)
  const Near = 4
  for y in Near ..< h - Near:
    for x in Near ..< w - Near:
      let v = soft[y * w + x]
      if v < floor: continue
      block spot:
        for dy in -Near .. Near:
          for dx in -Near .. Near:
            let other = soft[(y + dy) * w + x + dx]
            if other > v or (other == v and (dy < 0 or (dy == 0 and dx < 0))): break spot
        var
          code, odd = 0
          least = high(int)
          all = 0
        for d in 0 ..< Digits:
          var s = 0
          for dy in -1 .. 1:
            for dx in -1 .. 1: s += f.pairs[d][(y + dy) * w + x + dx]
          if s < 0: code = code or 1 shl d          # lit in the second, so it's a 1
          least = min(least, abs(s))
          all += abs(s)
        for d in 0 ..< Digits: odd = odd xor (code shr d and 1)
        let light = (code and 255) * Lots + lot
        if odd != 0 or light >= f.lights or least * Digits * 3 < all: break spot
        if v.float <= f.best[light].glow: break spot
        var sx, sy, s = 0.0
        for dy in -2 .. 2:
          for dx in -2 .. 2:
            let g = float(total[(y + dy) * w + x + dx])
            sx += g * dx.float
            sy += g * dy.float
            s += g
        f.best[light] = Seen(light: light, x: x.float + sx / s, y: y.float + sy / s, glow: v.float)

func look*(f: var Finder; state: int; grey: seq[int]) =
  ## Give it the pictures of one round, in order.
  if (state and 1) == 0:
    f.first = grey
    return
  var d = newSeq[int](grey.len)
  for i, v in grey: d[i] = f.first[i] - v
  if (state div 2) mod Digits == 0: f.pairs = @[]
  f.pairs.add d
  if f.pairs.len == Digits: f.search(state div 2 div Digits)

func seen*(f: Finder): seq[Seen] =
  for s in f.best:
    if s.glow > 0: result.add s
