## Finds where every light is, from a video of them blinking their own numbers.
##
## One light in six blinks at a time, so those lit are far apart. Each number is
## eight bits and a parity bit, and each bit is shown twice: as it is, then the
## other way round. The difference between the two is light on a dark ground
## wherever a light is, in a lit room too, and its sign is the bit.
import std/[algorithm, math]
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
    spots: seq[Seen]              # every spot blinking a light's number: the light
                                  # itself, and its reflections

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
  Finder(w: w, h: h, lights: lights)

func search(f: var Finder; lot: int) =
  ## Every light of this lot is one bright spot, in all its pictures alike.
  let (w, h) = (f.w, f.h)
  const
    Edge = 40                     # nothing is looked for this near the edge
    Reach = 5                     # how far a hand can drift in one digit's time
  # Whatever a digit is, its difference shows the same lights. So line each one
  # up with the first, in case the phone was moving.
  var
    bright: seq[(int, int)]       # brightness and place in the first picture
    drift: array[Digits, (int, int)]
  block:
    var tally = newSeq[int](1024)
    for v in f.pairs[0]: inc tally[min(1023, abs(v))]
    var (cut, n) = (1023, 0)
    while cut > 12 and n + tally[cut] < 2500:
      n += tally[cut]
      dec cut
    for y in Edge ..< h - Edge:
      for x in Edge ..< w - Edge:
        let v = abs(f.pairs[0][y * w + x])
        if v > cut: bright.add (min(v, 150), y * w + x)
  for d in 1 ..< Digits:
    var most = -1
    let (px, py) = drift[d - 1]
    for dy in max(-Edge + 8, py - Reach) .. min(Edge - 8, py + Reach):
      for dx in max(-Edge + 8, px - Reach) .. min(Edge - 8, px + Reach):
        var sum = 0
        for (v, i) in bright: sum += v * min(150, abs(f.pairs[d][i + dy * w + dx]))
        if sum > most or (sum == most and abs(dx - px) + abs(dy - py) < abs(drift[d][0] - px) + abs(drift[d][1] - py)):
          most = sum
          drift[d] = (dx, dy)
  var total, soft = newSeq[int](w * h)
  for d in 0 ..< Digits:
    let by = drift[d][1] * w + drift[d][0]
    for i in Edge * w ..< (h - Edge) * w: total[i] += abs(f.pairs[d][i + by])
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
  let floor = max(middle * 8 * 2, 16 * Digits * 3)
  const Near = 3
  for y in Edge ..< h - Edge:
    for x in Edge ..< w - Edge:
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
            for dx in -1 .. 1: s += f.pairs[d][(y + dy + drift[d][1]) * w + x + dx + drift[d][0]]
          if s < 0: code = code or 1 shl d          # lit in the second, so it's a 1
          least = min(least, abs(s))
          all += abs(s)
        for d in 0 ..< Digits: odd = odd xor (code shr d and 1)
        let light = (code and 255) * Lots + lot
        if odd != 0 or light >= f.lights or least * Digits * 5 < all: break spot
        var sx, sy, s = 0.0
        for dy in -2 .. 2:
          for dx in -2 .. 2:
            let g = float(total[(y + dy) * w + x + dx])
            sx += g * dx.float
            sy += g * dy.float
            s += g
        f.spots.add Seen(light: light, x: x.float + sx / s, y: y.float + sy / s, glow: v.float)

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

func sift(spots: seq[seq[Seen]]; first, count: int; pitch, slack: float): seq[Seen] =
  ## One string's lights without their reflections: the run of spots that best
  ## hangs together. Each spot chosen earns its keep by its brightness, and
  ## costs more the further it is from where the string could reach.
  const Look = 60                                   # lights to look back over
  type Step = object
    spot: Seen
    score: float
    before: int
  var
    steps: seq[Step]
    from0 = newSeq[int](count + 1)                  # where each light's steps start
    best = -1
    ahead: seq[int]                                 # the best step up to each light
  for i in 0 ..< count:
    from0[i] = steps.len
    for s in spots[first + i]:
      var
        score = 0.0
        before = -1
      let worth = 1 + clamp(0.5 * ln(s.glow), -0.8, 0.8)
      if best >= 0:                                 # start afresh, from anywhere
        score = steps[best].score - 5
        before = best
      for k in from0[max(0, i - Look)] ..< from0[i]:
        let
          o = steps[k].spot
          gap = float(s.light - o.light)
          pull = (hypot(s.x - o.x, s.y - o.y) - slack) / (gap * pitch)
        if pull > 1.6: continue
        let c = steps[k].score - (if pull > 1: 6 * (pull - 1) else: 0.0) - 0.04 * min(gap, 25) * max(0.0, pull)
        if c > score:
          score = c
          before = k
      steps.add Step(spot: s, score: score + worth, before: before)
    from0[i + 1] = steps.len
    for k in from0[i] ..< from0[i + 1]:
      if best < 0 or steps[k].score > steps[best].score: best = k
    ahead.add best
  while best >= 0:
    result.add steps[best].spot
    best = steps[best].before
  result.reverse

func middle(v: seq[float]): float = (if v.len == 0: 0.0 else: v.sorted[v.len div 2])

func seen*(f: Finder; strings: openArray[int]): seq[Seen] =
  ## Where each light is, for those that can be made out.
  var
    spots = newSeq[seq[Seen]](f.lights)
    glows: seq[float]
  for s in f.spots: glows.add s.glow
  let usual = max(1.0, glows.middle)
  for s in f.spots:
    var t = s
    t.glow /= usual
    spots[s.light].add t
  # The gap between lights, from ones that take the same turn: the phone can't
  # have moved between those.
  var gaps: seq[float]
  for i in 0 ..< f.lights - Lots:
    if spots[i].len == 0 or spots[i + Lots].len == 0: continue
    var near = Inf
    for a in spots[i]:
      for b in spots[i + Lots]: near = min(near, hypot(a.x - b.x, a.y - b.y))
    gaps.add near / Lots
  if gaps.len < 20: return
  gaps.sort
  let pitch = gaps[gaps.len * 7 div 10]
  # Each lot was filmed a few seconds after the last, so the phone has moved. A
  # string doesn't zigzag, so that shows how far.
  for pass in 0 .. 3:
    result = @[]
    var first = 0
    for count in strings:
      result.add spots.sift(first, count, pitch, if pass == 0: 2.0 * pitch elif pass == 1: pitch else: 3.0)
      first += count
    if pass == 3: break
    var shift: array[Lots, (float, float)]
    for _ in 1 .. 12:
      for lot in 1 ..< Lots:
        var dx, dy: seq[float]
        for k in 1 ..< result.len - 1:
          let (a, b, c) = (result[k - 1], result[k], result[k + 1])
          if b.light mod Lots != lot or a.light mod Lots == lot or c.light mod Lots == lot: continue
          if c.light - a.light > 4: continue
          let
            t = (b.light - a.light) / (c.light - a.light)
            (sa, sc) = (shift[a.light mod Lots], shift[c.light mod Lots])
          dx.add (1 - t) * (a.x + sa[0]) + t * (c.x + sc[0]) - b.x
          dy.add (1 - t) * (a.y + sa[1]) + t * (c.y + sc[1]) - b.y
        if dx.len >= 5: shift[lot] = (dx.middle, dy.middle)
    for list in spots.mitems:
      for s in list.mitems:
        s.x += shift[s.light mod Lots][0]
        s.y += shift[s.light mod Lots][1]
