## From dots in a video to places on a tree.
##
## The camera sees where a light is across and up, not how deep. But the lights
## are evenly spaced along each string, and the strings go round: so a string
## crossing the front one way must come back round the other. For each string, a
## search weighs every direction each light could be in, or that it hangs down
## the trunk, against every video at once, and that counts the turns. Then
## everything is adjusted together: the cameras, the tree's outline, and a
## smooth path for each string that passes through the dots.
import std/[algorithm, math]
import blink, lay

const
  Step = 10                       # lights between the points that shape a string
  Rings = 9                       # heights at which the tree's width is found

type
  View* = object                  # one video
    dots*: seq[Seen]
    about*: float                 # which way it looks from, radians round the tree
    x0, x1: float                 # the trunk: x0 + x1 * height
    size, y0: float               # pixels here for one pixel of the first video
    dip0, dip1: float             # how much nearer things look lower
    near: float                   # how much nearer things look wider
  Strand* = object                # one string
    first*, count*: int
    turn, height: seq[float]      # at every Step lights; radians, pixels down
    flare: seq[float]               # and how far out from the tree's outline, as a share
    a*, b*: int                   # the lights that are on the tree, a ..< b
    way*: float                   # which way round it goes, 1 or -1
    ok*: bool                     # enough was seen of it
  Survey* = object
    views*: seq[View]
    strands*: seq[Strand]
    top, bottom: float            # heights between which the tree's width is known
    radius: array[Rings, float]
    pitch: float                  # pixels between lights
    error*: float                 # typical, in pixels

func at(knots: seq[float]; i: float): float =
  let
    t = clamp(i / Step, 0.0, knots.len.float - 1.0001)
    k = int(t)
  knots[k] + (knots[k + 1] - knots[k]) * (t - k.float)

func wide(s: Survey; h: float): float =
  let
    t = clamp((h - s.top) / (s.bottom - s.top) * float(Rings - 1), -0.4, Rings - 0.6)
    k = clamp(int(t), 0, Rings - 2)
  max(1.0, s.radius[k] + (s.radius[k + 1] - s.radius[k]) * (t - k.float))

func project(s: Survey; v: View; turn, h, flare: float): (float, float) =
  let
    r = s.wide(h) * (1 + flare)
    (across, deep) = (sin(turn - v.about), cos(turn - v.about))
    y = v.y0 + v.size * h
  (v.x0 + v.x1 * h + v.size * r * across * (1 + v.near * deep), y + v.size * r * deep * (v.dip0 + v.dip1 * h))

# --- adjusting everything together ---

func pack(s: Survey): seq[float] =
  for t in s.strands:
    if t.ok:
      result.add t.turn
      for h in t.height: result.add h / 50
      for v in t.flare: result.add v * 3
  for r in s.radius: result.add r / 50
  for i in 0 ..< s.views.len:
    template v: untyped = s.views[i]
    result.add [v.x0 / 50, v.x1 * 10, v.dip0 * 10, v.dip1 * 5000, v.near * 10]
    if i > 0: result.add [v.about, v.y0 / 50, v.size * 10]
  result.add s.pitch / 5

func unpack(s: var Survey; p: seq[float]) =
  var at = 0
  template next(scale: float): float =
    inc at
    p[at - 1] / scale
  for t in s.strands.mitems:
    if t.ok:
      for v in t.turn.mitems: v = next(1)
      for v in t.height.mitems: v = next(1 / 50)
      for v in t.flare.mitems: v = next(3)
  for r in s.radius.mitems: r = next(1 / 50)
  for i, v in s.views.mpairs:
    v.x0 = next(1 / 50)
    v.x1 = next(10)
    v.dip0 = next(10)
    v.dip1 = next(5000)
    v.near = next(10)
    if i > 0:
      v.about = next(1)
      v.y0 = next(1 / 50)
      v.size = next(10)
  s.pitch = next(1 / 5)

type Row = seq[(int, float)]      # a residual's slope along each number it uses

func strays(s: Survey; blur: float; only = -1): (seq[float], seq[int]) =
  ## Everything that ought to be nothing, and where each string's part of that
  ## starts. With `only`, just that string's part.
  template add(v: float) = result[0].add v
  for which in 0 ..< s.strands.len:
    result[1].add result[0].len
    if only >= 0 and which != only: continue
    # Not a copy: this is done thousands of times.
    template t: untyped = s.strands[which]
    if not t.ok: continue
    for i in 0 ..< s.views.len:
      template v: untyped = s.views[i]
      for m in 0 ..< v.dots.len:
        template d: untyped = v.dots[m]
        if d.light < t.first + t.a: continue
        if d.light >= t.first + t.b: break          # they're in order
        let
          i = float(d.light - t.first)
          (x, y) = s.project(v, t.turn.at(i), t.height.at(i), t.flare.at(i))
          (dx, dy) = ((x - d.x) / blur, (y - d.y) / blur)
          calm = 1 / sqrt(1 + (dx * dx + dy * dy) / 9)      # one wild dot mustn't bend it
        add dx * calm
        add dy * calm
    for k in 0 ..< t.turn.len:
      add t.flare[k] / 0.25
      if k == 0: continue
      let
        r = s.wide((t.height[k] + t.height[k - 1]) / 2) * (1 + (t.flare[k] + t.flare[k - 1]) / 2)
        round = r * (t.turn[k] - t.turn[k - 1])
        fall = t.height[k] - t.height[k - 1]
        widen = s.wide(t.height[k]) * (1 + t.flare[k]) - s.wide(t.height[k - 1]) * (1 + t.flare[k - 1])
        long = sqrt(round * round + fall * fall + widen * widen) * (if round * t.way < 0: -1.0 else: 1.0)
      add (long / (s.pitch * Step) - 1) / 0.12
      add (t.flare[k] - t.flare[k - 1]) / 0.12
      if k > 1:                                     # nothing kinks
        add (r * (t.turn[k] - 2 * t.turn[k - 1] + t.turn[k - 2])) / (0.35 * s.pitch * Step)
        add (t.height[k] - 2 * t.height[k - 1] + t.height[k - 2]) / (0.25 * s.pitch * Step)
  if only >= 0: return
  result[1].add result[0].len
  for k in 1 ..< Rings - 1:
    add (s.radius[k + 1] - 2 * s.radius[k] + s.radius[k - 1]) / (2 * s.pitch)
  for i in 0 ..< s.views.len:
    template v: untyped = s.views[i]
    for q in [v.dip0 / 0.3, v.dip1 * 1000 / 0.4, (v.near - 0.15) / 0.15, v.x1 / 0.1]: add q
    if i > 0: add (v.size - 1) / 0.3

func solve(a: var seq[seq[float]]; b: var seq[float]) =
  ## Cholesky, in place.
  let n = b.len
  for i in 0 ..< n:
    for j in 0 .. i:
      var sum = a[i][j]
      for k in 0 ..< j: sum -= a[i][k] * a[j][k]
      a[i][j] = if i == j: sqrt(max(sum, 1e-12)) else: sum / a[j][j]
  for i in 0 ..< n:
    for k in 0 ..< i: b[i] -= a[i][k] * b[k]
    b[i] /= a[i][i]
  for i in countdown(n - 1, 0):
    for k in i + 1 ..< n: b[i] -= a[k][i] * b[k]
    b[i] /= a[i][i]

func cost(r: seq[float]): float =
  for v in r: result += v * v

func adjust(s: var Survey; rounds: int; blur: float): float {.discardable.} =
  ## Levenberg–Marquardt, with slopes found by nudging.
  var
    p = s.pack
    (r, parts) = s.strays(blur)
    now = r.cost
    damp = 1e-2
    owner: seq[int]                                 # the string each number shapes, or -1
  for which in 0 ..< s.strands.len:
    if s.strands[which].ok:
      for _ in 1 .. 3 * s.strands[which].turn.len: owner.add which
  while owner.len < p.len: owner.add -1
  for _ in 1 .. rounds:
    let n = p.len
    var slopes = newSeq[Row](r.len)
    for j in 0 ..< n:
      let was = p[j]
      p[j] = was + 1e-5
      s.unpack(p)
      p[j] = was
      let from0 = if owner[j] >= 0: parts[owner[j]] else: 0
      for i, v in s.strays(blur, owner[j])[0]:
        if v != r[from0 + i]: slopes[from0 + i].add (j, (v - r[from0 + i]) / 1e-5)
    var
      square = newSeq[seq[float]](n)
      down = newSeq[float](n)
    for row in square.mitems: row = newSeq[float](n)
    for i in 0 ..< slopes.len:
      template row: untyped = slopes[i]
      for x in 0 ..< row.len:
        let (j, a) = row[x]
        down[j] -= a * r[i]
        for y in 0 .. x: square[j][row[y][0]] += a * row[y][1]
    var better = false
    for _ in 1 .. 6:
      var
        a = square
        step = down
      for j in 0 ..< n: a[j][j] += damp * (a[j][j] + 1e-3)
      a.solve(step)
      var q = p
      for j in 0 ..< n: q[j] += step[j]
      s.unpack(q)
      let
        there = s.strays(blur)[0]
        cost = there.cost
      if cost < now:
        better = now - cost > 1e-4 * now
        (p, r, now) = (q, there, cost)
        damp = max(1e-7, damp / 5)
        break
      damp *= 6
    s.unpack(p)
    if not better: break
  now

# --- the first guess ---

func quantile(v: seq[float]; q: float): float =
  if v.len == 0: return 0
  v.sorted[min(v.high, int(q * v.len.float))]

func tidy(dots: seq[Seen]; strings: openArray[int]; pitch: float): seq[Seen] =
  ## Without loners: a light must be within the string's reach of at least half
  ## of the two seen before it and the two seen after.
  var first = 0
  for count in strings:
    var mine: seq[Seen]
    for d in dots:
      if d.light >= first and d.light < first + count: mine.add d
    for i, d in mine:
      var near, far = 0
      for j in max(0, i - 2) .. min(mine.high, i + 2):
        if j == i: continue
        let reach = (1.3 * abs(mine[j].light - d.light).float + 2) * pitch
        if hypot(mine[j].x - d.x, mine[j].y - d.y) <= reach: inc near else: inc far
      if near >= far and near > 0: result.add d
    first += count

func outline(s: Survey; dots: seq[Seen]; radius: var array[Rings, float]): (float, float) =
  ## The trunk's line, and the width at each height, from the outermost dots.
  ## In the pixels of whichever video they're from.
  var rows: seq[(float, float, float)]              # height, middle, dots
  let
    ys = block:
      var v: seq[float]
      for d in dots: v.add d.y
      v
    (top, bottom) = (ys.quantile(0.005), ys.quantile(0.995))
  var known: array[Rings, bool]
  for k in 0 ..< Rings:
    var xs: seq[float]
    let y = top + k.float / float(Rings - 1) * (bottom - top)
    for d in dots:
      if abs(d.y - y) <= (bottom - top) / Rings * 0.75: xs.add d.x
    if xs.len < 6: continue
    let (l, r) = (xs.quantile(0.03), xs.quantile(0.97))
    rows.add (y, (l + r) / 2, sqrt(xs.len.float))
    radius[k] = max(2 * s.pitch, (r - l) / 2 * 1.03)
    known[k] = true
  for k in 0 ..< Rings:                             # borrow from the nearest that's known
    if known[k]: continue
    for gap in 1 ..< Rings:
      if k >= gap and known[k - gap]: radius[k] = radius[k - gap]
      elif k + gap < Rings and known[k + gap]: radius[k] = radius[k + gap]
      else: continue
      break
  var n, sx, sy, sxx, sxy = 0.0
  for (x, y, w) in rows:
    n += w
    sx += w * x
    sy += w * y
    sxx += w * x * x
    sxy += w * x * y
  let slope = clamp((n * sxy - sx * sy) / max(1e-9, n * sxx - sx * sx), -0.12, 0.12)
  ((sy - slope * sx) / max(1e-9, n), slope)

const
  Few = 4                         # lights to a step of the search
  Ways = 48                       # directions it tells apart

func loose(s: Survey; t: Strand; atEnd: bool): int =
  ## How many lights at one end of a string hang down the trunk: the longest
  ## run that falls, away from the tree, more than it moves sideways.
  const Views = 4
  var
    last: array[Views, Seen]
    begun: array[Views, bool]
    fall, aside, off, best = 0.0
    n = 0
  for k in 0 ..< t.count div 2:                     # from the very end inwards
    let light = if atEnd: t.first + t.count - 1 - k else: t.first + k
    for i in 0 ..< min(Views, s.views.len):
      template v: untyped = s.views[i]
      for m in 0 ..< v.dots.len:
        if v.dots[m].light != light: continue
        let d = v.dots[m]
        let h = (d.y - v.y0) / v.size
        # A stray: further from the last one than the string could reach.
        if begun[i] and hypot(last[i].x - d.x, last[i].y - d.y) >
            (1.3 * float(abs(last[i].light - d.light)) + 2) * s.pitch * v.size: continue
        inc n
        off += abs(d.x - v.x0 - v.x1 * h) / (v.size * s.wide(h))
        if begun[i]:
          fall += (last[i].y - d.y) / v.size
          aside += abs(last[i].x - d.x) / v.size
        last[i] = d
        begun[i] = true
    let so = fall - 0.9 * aside                     # goes up only while it falls
    if n >= 5 and so > best and fall > 3 * s.pitch and off / n.float < 0.45:
      best = so
      result = k + 1

func trace(s: Survey; t: Strand; way: float): (float, seq[float], int, int) =
  ## The best way round for one string: how badly it fits, the turn at each
  ## step in radians, and which steps are on the tree.
  let steps = (t.count + Few - 1) div Few
  type Mark = object
    view: int
    x, h: float
  var
    marks = newSeq[seq[Mark]](steps)
    heights = newSeq[float](steps)
    seen = newSeq[bool](steps)
  for i in 0 ..< s.views.len:
    template v: untyped = s.views[i]
    for d in v.dots:
      if d.light < t.first or d.light >= t.first + t.count: continue
      let k = (d.light - t.first) div Few
      marks[k].add Mark(view: i, x: d.x, h: (d.y - v.y0) / v.size)
  for k, m in marks:
    if m.len == 0: continue
    seen[k] = true
    for q in m: heights[k] += q.h / m.len.float
  for k in 0 ..< steps:                             # in between, a straight line
    if seen[k]: continue
    var (a, b) = (k, k)
    while a >= 0 and not seen[a]: dec a
    while b < steps and not seen[b]: inc b
    heights[k] =
      if a < 0 and b >= steps: s.top
      elif a < 0: heights[b]
      elif b >= steps: heights[a]
      else: heights[a] + (heights[b] - heights[a]) * float(k - a) / float(b - a)
  let hung = [s.loose(t, false), s.loose(t, true)]
  # What hangs goes down. What goes quickly sideways is wound round something.
  var sideways = newSeq[float](steps)
  for i in 0 ..< s.views.len:
    var
      last = -1
      was = 0.0
    for k in 0 ..< steps:
      var x, n = 0.0
      for m in marks[k]:
        if m.view == i:
          x += m.x
          n += 1
      if n == 0: continue
      x /= n
      if last >= 0 and k - last <= 4:
        let speed = abs(x - was) / (float((k - last) * Few) * s.pitch * s.views[i].size)
        for j in last + 1 .. k: sideways[j] += min(4.0, pow(speed / 0.35, 2))
      last = k
      was = x
  const
    Trunk = Ways                                    # one more place to be
    Slice = 2 * PI / Ways
  var
    cost = newSeq[array[Ways + 1, float]](steps)
    came = newSeq[array[Ways + 1, int]](steps)
    jump = newSeq[array[Ways + 1, int]](steps)
    left = newSeq[array[Ways + 1, bool]](steps)     # has been on the tree and gone in
  for k in 0 ..< steps:
    let
      r = s.wide(heights[k])
      hangs = (k + 1) * Few <= hung[0] or t.count - k * Few <= hung[1]
    for w in 0 .. Ways:
      var here = if w == Trunk: 0.12 + (if hangs: 0.0 else: sideways[k]) elif hangs: 20.0 else: 0.0
      for i in 0 ..< s.views.len:
        template v: untyped = s.views[i]
        var
          bad = 0.0
          n = 0
        let deep = cos(w.float * Slice - v.about)
        for m in marks[k]:
          if m.view != i: continue
          inc n
          let
            middle = v.x0 + v.x1 * m.h
            wide = v.size * s.wide(m.h)
          bad +=
            (if w == Trunk: min(6.0, pow((m.x - middle) / (0.3 * wide + 6), 2)) + 0.25
             else: min(6.0, pow((m.x - middle - wide * sin(w.float * Slice - v.about)) / (0.13 * wide + 5), 2)))
        if n > 0:
          here += bad / n.float * min(2.0, sqrt(n.float))
          if w != Trunk and deep < -0.2: here += 1.2          # seen right through the tree?
        elif w != Trunk and deep > 0.5: here += 0.45          # missing, though facing us
      if k == 0:
        cost[k][w] = here
        came[k][w] = -1
        continue
      var least = Inf
      if w == Trunk:
        for p in 0 .. Ways:
          let c = cost[k - 1][p] + (if p == Trunk: 0.0 else: 2.5)
          if c < least:
            least = c
            came[k][w] = p
        left[k][w] = came[k][w] != Trunk or left[k - 1][Trunk]
        # A loose end hangs down from where it leaves the tree.
        let climbs = (if left[k][w]: heights[k - 1] - heights[k] else: heights[k] - heights[k - 1])
        least += 3 * clamp(climbs / (0.3 * Few * s.pitch), 0.0, 1.0)
      else:
        let
          due = Few.float * s.pitch * 0.9 / ((r + s.wide(heights[k - 1])) / 2) / Slice
          most = min(Ways - 1, int(2.2 * due) + 2)
        for step in 0 .. most:
          let
            p = ((w - (if way > 0: step else: -step)) mod Ways + Ways) mod Ways
            off = (step.float - due) / (0.5 * due + 0.7)
            c = cost[k - 1][p] + 0.6 * off * off
          if c < least:
            least = c
            came[k][w] = p
            jump[k][w] = step
        if not left[k - 1][Trunk] and cost[k - 1][Trunk] + 2.5 < least:
          least = cost[k - 1][Trunk] + 2.5
          came[k][w] = Trunk
      cost[k][w] = least + here
  var w = 0
  for p in 0 .. Ways:
    if cost[steps - 1][p] < cost[steps - 1][w]: w = p
  result[0] = cost[steps - 1][w]
  result[1] = newSeq[float](steps)
  var path = newSeq[int](steps)
  for k in countdown(steps - 1, 0):
    path[k] = w
    w = came[k][w]
  (result[2], result[3]) = (0, steps)
  while result[2] < steps and path[result[2]] == Trunk: inc result[2]
  while result[3] > result[2] and path[result[3] - 1] == Trunk: dec result[3]
  if result[2] >= result[3]: return
  template due(k: int): float = way * Few.float * s.pitch * 0.9 / s.wide(heights[k])
  result[1][result[2]] = path[result[2]].float * Slice
  for k in result[2] + 1 ..< result[3]: result[1][k] = result[1][k - 1] + way * jump[k][path[k]].float * Slice
  for k in countdown(result[2] - 1, 0): result[1][k] = result[1][k + 1] - due(k)
  for k in result[3] ..< steps: result[1][k] = result[1][k - 1] + due(k)

func wind(s: var Survey): float =
  ## Trace every string, whichever way round suits it. Gives how badly it fits.
  for t in s.strands.mitems:
    if not t.ok: continue
    let (there, back) = (s.trace(t, 1), s.trace(t, -1))
    t.way = if there[0] <= back[0]: 1.0 else: -1.0
    let (cost, turns, a, b) = if t.way > 0: there else: back
    result += cost
    t.a = a * Few
    t.b = min(t.count, b * Few)
    if t.b - t.a < 30:
      t.ok = false
      continue
    # The points that shape it.
    let knots = (t.count + Step - 1) div Step + 1
    t.turn = newSeq[float](knots)
    t.height = newSeq[float](knots)
    t.flare = newSeq[float](knots)
    var
      lights: seq[float]
      heights: seq[float]
    for i in t.a ..< t.b:
      var
        h = 0.0
        n = 0
      for which in 0 ..< s.views.len:
        template v: untyped = s.views[which]
        for m in 0 ..< v.dots.len:
          if v.dots[m].light == t.first + i:
            template d: untyped = v.dots[m]
            h += (d.y - v.y0) / v.size
            inc n
      if n > 0:
        lights.add i.float
        heights.add h / n.float
    for k in 0 ..< knots:
      let
        i = float(k * Step)
        at = clamp(i / Few - 0.5, 0.0, turns.len.float - 1.001)
        m = int(at)
      t.turn[k] = turns[m] + (turns[m + 1] - turns[m]) * (at - m.float)
      var j = 0
      while j < lights.high - 1 and lights[j + 1] < i: inc j
      t.height[k] =
        if i <= lights[0]: heights[0]
        elif i >= lights[^1]: heights[^1]
        else: heights[j] + (heights[j + 1] - heights[j]) * (i - lights[j]) / (lights[j + 1] - lights[j])

func spread(s: Survey): float =
  ## Typical distance of a dot from where the model has it.
  var off: seq[float]
  for which in 0 ..< s.views.len:
    template v: untyped = s.views[which]
    for d in v.dots:
      for t in s.strands:
        if t.ok and d.light >= t.first + t.a and d.light < t.first + t.b:
          let
            i = float(d.light - t.first)
            (x, y) = s.project(v, t.turn.at(i), t.height.at(i), t.flare.at(i))
          off.add hypot(x - d.x, y - d.y)
  off.quantile(0.5)

func survey*(seen: seq[seq[Seen]]; strings: openArray[int]): Survey =
  ## `seen` are the lights found in each video, the front first. `strings` is how
  ## many lights are on each string.
  func pitchOf(dots: seq[Seen]): float =
    ## Between lights a few apart, where they aren't foreshortened.
    var
      gaps: seq[float]
      j = 0
    for i in 0 ..< dots.len:
      j = max(j, i)
      while j < dots.len and dots[j].light < dots[i].light + 6: inc j
      if j < dots.len and dots[j].light <= dots[i].light + 8:
        gaps.add hypot(dots[i].x - dots[j].x, dots[i].y - dots[j].y) / float(dots[j].light - dots[i].light)
    gaps.quantile(0.9)
  var videos: seq[seq[Seen]]
  for dots in seen: videos.add dots.tidy(strings, dots.pitchOf)
  if videos.len == 0 or videos[0].len < 40: return
  result.pitch = videos[0].pitchOf
  var first = 0
  for count in strings:
    var n = 0
    for d in videos[0]: n += ord(d.light >= first and d.light < first + count)
    result.strands.add Strand(first: first, count: count, b: count, ok: n >= 15)
    first += count
  var ys: seq[float]
  for d in videos[0]: ys.add d.y
  result.top = ys.quantile(0.005)
  result.bottom = ys.quantile(0.995)
  var front = View(size: 1, near: 0.12, dots: videos[0])
  (front.x0, front.x1) = result.outline(videos[0], result.radius)
  result.views.add front

  # Another video: match heights by the lights in both, then try it from every
  # side and keep the one that the strings can be traced best from.
  for extra in 1 ..< videos.len:
    let dots = videos[extra]
    if dots.len < 40: continue
    var both: seq[(float, float)]                   # height in the first, and in this
    for d in dots:
      for e in videos[0]:
        if d.light == e.light: both.add (e.y, d.y)
    var v = View(dots: dots, near: 0.12)
    if both.len >= 30:
      both.sort
      var lo, hi: array[2, seq[float]]
      for i, (a, b) in both:
        if i < both.len div 3:
          lo[0].add a
          lo[1].add b
        elif i >= both.len * 2 div 3:
          hi[0].add a
          hi[1].add b
      v.size = clamp((hi[1].quantile(0.5) - lo[1].quantile(0.5)) / max(1.0, hi[0].quantile(0.5) - lo[0].quantile(0.5)), 0.3, 3.0)
      v.y0 = (lo[1].quantile(0.5) + hi[1].quantile(0.5) - v.size * (lo[0].quantile(0.5) + hi[0].quantile(0.5))) / 2
    else:
      v.size = dots.pitchOf / result.pitch
      var there: seq[float]
      for d in dots: there.add d.y
      v.y0 = there.quantile(0.5) - v.size * ys.quantile(0.5)
    var wide: array[Rings, float]
    let (x0, slope) = result.outline(dots, wide)
    (v.x0, v.x1) = (x0 + slope * v.y0, slope * v.size)      # by height in the first
    var
      best = result
      least = Inf
    for side in 0 ..< 24:
      var trial = result
      v.about = side.float / 24 * 2 * PI
      trial.views.add v
      let c = trial.wind
      if c < least:
        least = c
        best = trial
    result = best
  discard result.wind
  result.adjust(15, 3 * result.pitch)
  result.adjust(25, 0.7 * result.pitch)
  result.error = result.spread / result.pitch       # in gaps between lights

func spots*(s: Survey): seq[Spot] =
  ## One for each light, in the order they're wired. Those that aren't on the
  ## tree say where they'd be if they were.
  var
    lo = Inf
    hi = -Inf
    most = 0.0
  for t in s.strands:
    if t.ok:
      for i in t.a ..< t.b:
        let h = t.height.at(i.float)
        lo = min(lo, h)
        hi = max(hi, h)
        most = max(most, s.wide(h) * (1 + t.flare.at(i.float)))
  for t in s.strands:
    for i in 0 ..< t.count:
      if not t.ok: result.add Spot()
      else:
        let h = t.height.at(i.float)
        result.add Spot(on: i >= t.a and i < t.b, turn: t.turn.at(i.float) / (2 * PI),
                        down: clamp((h - lo) / (hi - lo), 0.0, 1.0), radius: clamp(s.wide(h) * (1 + t.flare.at(i.float)) / most, 0.0, 1.0))

func broad*(s: Survey): float =
  ## The widest radius, for a tree 1 high.
  var
    lo = Inf
    hi = -Inf
    most = 0.0
  for t in s.strands:
    if t.ok:
      for i in t.a ..< t.b:
        let h = t.height.at(i.float)
        lo = min(lo, h)
        hi = max(hi, h)
        most = max(most, s.wide(h) * (1 + t.flare.at(i.float)))
  most / max(1.0, hi - lo)

func where*(s: Survey; v: View; light: int): (float, float) =
  ## Where one should show in a video, to compare.
  for t in s.strands:
    if t.ok and light >= t.first and light < t.first + t.count:
      return s.project(v, t.turn.at(float(light - t.first)), t.height.at(float(light - t.first)), t.flare.at(float(light - t.first)))

func tall*(s: Survey): float =
  ## The tree's height, in gaps between lights.
  var
    lo = Inf
    hi = -Inf
  for t in s.strands:
    if t.ok:
      for i in t.a ..< t.b:
        lo = min(lo, t.height.at(i.float))
        hi = max(hi, t.height.at(i.float))
  (hi - lo) / s.pitch
