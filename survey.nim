## From dots in a video to places on a tree.
##
## The camera sees where a light is across and up, not how deep. But the lights
## are evenly spaced along each string, and the strings go round: so a string
## crossing the front one way must come back round the other. That gives a first
## guess, turn by turn. Then everything is adjusted together: the tree's
## outline, the camera, and a smooth path for each string that passes through
## the dots and keeps the lights evenly spaced where there are none.
import std/[algorithm, math]
import blink, lay

const
  Step = 15                       # lights between the points that shape a string
  Rings = 5                       # heights at which the tree's width is found

type
  View* = object                  # one video
    dots*: seq[Seen]
    about: float                  # which way it looks from, radians round the tree
    x0, x1: float                 # the trunk: x0 + x1 * height
    size, y0: float               # pixels here for one pixel of the first video
    dip0, dip1: float             # how much nearer things look lower
    near: float                   # how much nearer things look wider
  Strand* = object                # one string
    first*, count*: int
    turn, height: seq[float]      # at every Step lights; radians, pixels down
    a*, b*: int                   # the lights that are on the tree, a ..< b
    way: float                    # which way round it goes, 1 or -1
    hung: array[2, bool]          # a loose end was seen: at the start, at the end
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

func project(s: Survey; v: View; turn, h: float): (float, float) =
  let
    r = s.wide(h)
    (across, deep) = (sin(turn - v.about), cos(turn - v.about))
    y = v.y0 + v.size * h
  (v.x0 + v.x1 * h + v.size * r * across * (1 + v.near * deep), y + v.size * r * deep * (v.dip0 + v.dip1 * h))

# --- adjusting everything together ---

func pack(s: Survey): seq[float] =
  for t in s.strands:
    if t.ok:
      result.add t.turn
      for h in t.height: result.add h / 50
  for r in s.radius: result.add r / 50
  for i, v in s.views:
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

func strays(s: Survey; blur: float): seq[float] =
  ## Everything that ought to be nothing.
  for v in s.views:
    for d in v.dots:
      for t in s.strands:
        if not t.ok or d.light < t.first + t.a or d.light >= t.first + t.b: continue
        let
          i = float(d.light - t.first)
          (x, y) = s.project(v, t.turn.at(i), t.height.at(i))
          (dx, dy) = ((x - d.x) / blur, (y - d.y) / blur)
          calm = 1 / sqrt(1 + (dx * dx + dy * dy) / 9)      # one wild dot mustn't bend it
        result.add dx * calm
        result.add dy * calm
  for t in s.strands:
    if not t.ok: continue
    for k in 0 ..< t.turn.len - 1:
      let
        h = (t.height[k] + t.height[k + 1]) / 2
        r = s.wide(h)
        round = r * (t.turn[k + 1] - t.turn[k])
        fall = t.height[k + 1] - t.height[k]
        widen = s.wide(t.height[k + 1]) - s.wide(t.height[k])
        long = sqrt(round * round + fall * fall + widen * widen) * (if round * t.way < 0: -1.0 else: 1.0)
      result.add (long / (s.pitch * Step) - 1) / 0.06
      if k > 0:                                     # nothing kinks
        result.add (r * (t.turn[k + 1] - 2 * t.turn[k] + t.turn[k - 1])) / (0.2 * s.pitch * Step)
        result.add (t.height[k + 1] - 2 * t.height[k] + t.height[k - 1]) / (0.12 * s.pitch * Step)
  for k in 1 ..< Rings - 1:
    result.add (s.radius[k + 1] - 2 * s.radius[k] + s.radius[k - 1]) / (4 * s.pitch)
  for i, v in s.views:
    result.add [v.dip0 / 0.3, v.dip1 * 1000 / 0.4, (v.near - 0.15) / 0.15, v.x1 / 0.1]
    if i > 0: result.add (v.size - 1) / 0.3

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
    r = s.strays(blur)
    now = r.cost
    damp = 1e-2
  for _ in 1 .. rounds:
    let n = p.len
    var slopes = newSeq[Row](r.len)
    for j in 0 ..< n:
      let was = p[j]
      p[j] = was + 1e-5
      s.unpack(p)
      p[j] = was
      for i, v in s.strays(blur):
        if v != r[i]: slopes[i].add (j, (v - r[i]) / 1e-5)
    var
      square = newSeq[seq[float]](n)
      down = newSeq[float](n)
    for row in square.mitems: row = newSeq[float](n)
    for i, row in slopes:
      for (j, a) in row:
        down[j] -= a * r[i]
        for (k, b) in row:
          if k <= j: square[j][k] += a * b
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
        there = s.strays(blur)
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

func tidy(dots: seq[Seen]; first, count: int; pitch: float): seq[Seen] =
  ## Dots of one string, without any that are too far from the lights next to
  ## them on it. A light 3 along can't be further than 3 gaps.
  var mine: seq[Seen]
  for d in dots:
    if d.light >= first and d.light < first + count: mine.add d
  for i, d in mine:
    var near, far = 0
    for j in max(0, i - 6) .. min(mine.high, i + 6):
      let gap = abs(mine[j].light - d.light)
      if j == i or gap > 10: continue
      if hypot(mine[j].x - d.x, mine[j].y - d.y) <= gap.float * pitch * 1.4 + 3: inc near
      else: inc far
    if near >= 2 and near > far: result.add d

func outline(s: var Survey; dots: seq[Seen]) =
  ## The trunk and the width at each height, from the outermost dots.
  var ys: seq[float]
  for d in dots: ys.add d.y
  s.top = quantile(ys, 0.005)
  s.bottom = quantile(ys, 0.995)
  const Bins = 9
  var rows: seq[(float, float, float, float)]       # height, middle, half width, weight
  for b in 0 ..< Bins:
    var xs: seq[float]
    let y = s.top + (b.float + 0.5) / Bins * (s.bottom - s.top)
    for d in dots:
      if abs(d.y - y) <= (s.bottom - s.top) / Bins * 0.6: xs.add d.x
    if xs.len < 8: continue
    let (l, r) = (quantile(xs, 0.02), quantile(xs, 0.98))
    rows.add (y, (l + r) / 2, (r - l) / 2, xs.len.float)
  func line(rows: seq[(float, float)]; weights: seq[float]): (float, float) =
    var n, sx, sy, sxx, sxy = 0.0
    for i, (x, y) in rows:
      let w = weights[i]
      n += w
      sx += w * x
      sy += w * y
      sxx += w * x * x
      sxy += w * x * y
    let slope = (n * sxy - sx * sy) / max(1e-9, n * sxx - sx * sx)
    ((sy - slope * sx) / n, slope)
  var
    middles, widths: seq[(float, float)]
    weights: seq[float]
  for (y, m, w, n) in rows:
    middles.add (y, m)
    widths.add (y, w)
    weights.add sqrt(n)
  let
    (m0, m1) = line(middles, weights)
    (w0, w1) = line(widths, weights)
  s.views[0].x0 = m0
  s.views[0].x1 = m1
  for k in 0 ..< Rings:
    let y = s.top + k.float / float(Rings - 1) * (s.bottom - s.top)
    s.radius[k] = max(2 * s.pitch, (w0 + w1 * y) * 1.02)

func unwind(s: Survey; t: var Strand; dots: seq[Seen]) =
  ## Follow one string from dot to dot and count the turns.
  func slope(i: int): (float, float) =              # across and down, per light
    var n, sl, sx, sy, sll, slx, sly = 0.0
    for d in dots:
      let gap = d.light - dots[i].light
      if abs(gap) <= 5:
        n += 1
        sl += gap.float
        sx += d.x
        sy += d.y
        sll += float(gap * gap)
        slx += gap.float * d.x
        sly += gap.float * d.y
    let det = max(1e-9, n * sll - sl * sl)
    ((n * slx - sl * sx) / det, (n * sly - sl * sy) / det)
  var lean = 0.0
  for i in 0 ..< dots.len:                          # most of what's seen is at the front
    let (a, d) = slope(i)
    if abs(a) > abs(d): lean += a
  t.way = if lean < 0: -1.0 else: 1.0
  var
    lights, turns: seq[float]
    last = 0.0
  for i, d in dots:
    let
      v = s.views[0]
      r = s.wide(d.y)
      u = clamp((d.x - v.x0 - v.x1 * d.y) / r, -1.0, 1.0)
      (a, _) = slope(i)
      angle = if a * t.way >= 0 or abs(u) > 0.93: arcsin(u) else: PI - arcsin(u)
    if lights.len == 0: last = angle
    else:
      let guess = last + t.way * (d.light.float - lights[^1]) * s.pitch / r
      last = angle + 2 * PI * round((guess - angle) / (2 * PI))
    lights.add d.light.float
    turns.add last
  # Pull the points that shape it out of that, evenly spaced past the ends.
  let knots = (t.count + Step - 1) div Step + 1
  t.turn = newSeq[float](knots)
  t.height = newSeq[float](knots)
  let fall = (dots[^1].y - dots[0].y) / max(1.0, lights[^1] - lights[0])
  for k in 0 ..< knots:
    let i = float(t.first + k * Step)
    var j = 0
    while j < lights.high - 1 and lights[j + 1] < i: inc j
    if i <= lights[0]:
      t.height[k] = dots[0].y + fall * (i - lights[0])
      t.turn[k] = turns[0] + t.way * (i - lights[0]) * s.pitch / s.wide(t.height[k])
    elif i >= lights[^1]:
      t.height[k] = dots[^1].y + fall * (i - lights[^1])
      t.turn[k] = turns[^1] + t.way * (i - lights[^1]) * s.pitch / s.wide(t.height[k])
    else:
      let f = (i - lights[j]) / (lights[j + 1] - lights[j])
      t.turn[k] = turns[j] + f * (turns[j + 1] - turns[j])
      t.height[k] = dots[j].y + f * (dots[j + 1].y - dots[j].y)

func trunk(s: Survey; dots: seq[Seen]): seq[Seen] =
  ## Without the lights of a loose end. Those hang: straight down the middle.
  var hangs = newSeq[bool](dots.len)
  let v = s.views[0]
  for i, d in dots:
    var n, up, over = 0.0
    for j in max(0, i - 4) .. min(dots.high, i + 4):
      let gap = float(dots[j].light - d.light)
      if gap != 0 and abs(gap) <= 8:
        n += 1
        up += abs(dots[j].y - d.y) / abs(gap)
        over += abs(dots[j].x - d.x) / abs(gap)
    let middle = abs(d.x - v.x0 - v.x1 * d.y) < 0.25 * s.wide(d.y) + 3 * s.pitch
    hangs[i] = n > 0 and up / n > 0.65 * s.pitch and over / n < 0.45 * s.pitch and middle
  var (a, b) = (0, dots.len)
  for i in 0 ..< dots.len:                          # only at an end, and most of it
    var n = 0
    for j in 0 .. i: n += ord(hangs[j])
    if n * 3 > (i + 1) * 2 and n >= 2: a = i + 1
  for i in countdown(dots.high, 0):
    var n = 0
    for j in i .. dots.high: n += ord(hangs[j])
    if n * 3 > (dots.len - i) * 2 and n >= 2: b = i
  if b - a < dots.len div 3: dots else: dots[a ..< b]

func spread(s: Survey; blur: float): float =
  ## Typical distance of a dot from where the model has it.
  var off: seq[float]
  for v in s.views:
    for d in v.dots:
      for t in s.strands:
        if t.ok and d.light >= t.first + t.a and d.light < t.first + t.b:
          let
            i = float(d.light - t.first)
            (x, y) = s.project(v, t.turn.at(i), t.height.at(i))
          off.add hypot(x - d.x, y - d.y)
  off.quantile(0.5)

func ends(s: var Survey) =
  ## Which lights are on the tree. Past the last one seen, a string may just be
  ## round the back. If it would have come round to a camera again, and didn't,
  ## then somewhere back there it went down the trunk.
  for t in s.strands.mitems:
    if not t.ok: continue
    var seen = newSeq[bool](t.count)
    for v in s.views:
      for d in v.dots:
        let i = d.light - t.first
        if i >= t.a and i < t.b: seen[i] = true
    let (first, last) = (seen.find(true), t.count - 1 - seen.reversed.find(true))
    func faces(s: Survey; t: Strand; i: int): bool =
      for v in s.views:
        if cos(t.turn.at(i.float) - v.about) > 0.45: return true
    var
      due = 0
      still = last + 1                              # as far as it stays out of sight
    for i in last + 1 ..< t.count: due += ord(s.faces(t, i))
    while still < t.count and not s.faces(t, still): inc still
    t.b = if due > 5: min(still, t.b) elif t.hung[1]: min(t.b, still) else: t.count
    due = 0
    still = first
    for i in 0 ..< first: due += ord(s.faces(t, i))
    while still > 0 and not s.faces(t, still - 1): dec still
    t.a = if due > 5: max(still, t.a) elif t.hung[0]: max(t.a, still) else: 0

func survey*(videos: seq[seq[Seen]]; strings: seq[int]): Survey =
  ## `videos` are the dots found in each, the front first. `strings` is how
  ## many lights are on each string.
  result.views.add View(size: 1, near: 0.15, dots: videos[0])
  var gaps: seq[float]
  for i in 1 ..< videos[0].len:
    let (a, b) = (videos[0][i - 1], videos[0][i])
    if b.light == a.light + 1: gaps.add hypot(a.x - b.x, a.y - b.y)
  if gaps.len < 20: return
  result.pitch = quantile(gaps, 0.8)
  var
    kept: seq[seq[Seen]]
    first = 0
  for count in strings:
    kept.add videos[0].tidy(first, count, result.pitch)
    first += count
  var all: seq[Seen]
  for k in kept: all.add k
  if all.len < 40: return
  result.outline(all)
  first = 0
  all = @[]
  for i, count in strings:
    let dots = result.trunk(kept[i])
    var t = Strand(first: first, count: count, a: 0, b: count, ok: dots.len >= 15)
    if t.ok:
      t.a = dots[0].light - first
      t.b = dots[^1].light - first + 1
      t.hung = [dots[0].light != kept[i][0].light, dots[^1].light != kept[i][^1].light]
      if not t.hung[0]: t.a = 0
      if not t.hung[1]: t.b = count
      all.add dots
      kept[i] = dots
    result.strands.add t
    first += count
  if all.len < 40: return
  result.outline(all)
  result.views[0].dots = all
  for i, t in result.strands.mpairs:
    if t.ok: result.unwind(t, kept[i])
  result.adjust(12, 3 * result.pitch)
  result.adjust(15, 0.4 * result.pitch)

  # Another video: try it from every side, keep the best, adjust it all again.
  for extra in 1 ..< videos.len:
    var dots: seq[Seen]
    for t in result.strands:
      for d in videos[extra].tidy(t.first, t.count, result.pitch):
        if d.light >= t.first + t.a and d.light < t.first + t.b: dots.add d
    if dots.len < 40: continue
    var ys, hs: seq[float]
    for d in dots:
      for t in result.strands:
        if t.ok and d.light >= t.first and d.light < t.first + t.count:
          ys.add d.y
          hs.add t.height.at(float(d.light - t.first))
    var
      best = result
      least = Inf
      v = View(dots: dots, size: (ys.quantile(0.9) - ys.quantile(0.1)) / (hs.quantile(0.9) - hs.quantile(0.1)), near: 0.15)
    v.y0 = ys.quantile(0.5) - v.size * hs.quantile(0.5)
    var xs: seq[float]
    for d in dots: xs.add d.x
    v.x0 = (xs.quantile(0.03) + xs.quantile(0.97)) / 2
    for side in 0 ..< 24:
      var trial = result
      v.about = side.float / 24 * 2 * PI
      trial.views.add v
      let c = trial.strays(3 * result.pitch).cost
      if c < least:
        least = c
        best = trial
    result = best
    result.adjust(12, 2 * result.pitch)
    result.adjust(15, 0.4 * result.pitch)
  result.ends()
  result.error = result.spread(1) / result.pitch     # in gaps between lights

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
        most = max(most, s.wide(h))
  for t in s.strands:
    for i in 0 ..< t.count:
      if not t.ok: result.add Spot()
      else:
        let h = t.height.at(i.float)
        result.add Spot(on: i >= t.a and i < t.b, turn: t.turn.at(i.float) / (2 * PI),
                        down: clamp((h - lo) / (hi - lo), 0.0, 1.0), radius: min(1.0, s.wide(h) / most))

func broad*(s: Survey): float =
  ## The widest radius, for a tree 1 high.
  var
    lo = Inf
    hi = -Inf
    most = 0.0
  for t in s.strands:
    if t.ok:
      for h in [t.height.at(t.a.float), t.height.at(t.b.float - 1)]:
        lo = min(lo, h)
        hi = max(hi, h)
        most = max(most, s.wide(h))
  most / max(1.0, hi - lo)
