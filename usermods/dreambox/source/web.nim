## The browser front end: buttons, video in, pixels out. The box itself is in dreambox.nim.
import std/[algorithm, math, sequtils, strutils, sugar]
import browser, footage
import dreambox, dither, scenes, palette, lay, tree, packets, player, seed, gif, stage,
       blink, survey, tape

# --- state ---

type
  Colour = array[3, float]
  Ramp = array[7, Colour]
  Source = enum
    FromFire, FromSea, FromVideo, FromLoop
  Where = enum
    After, Before

const
  FireRamp: Ramp = [[6.0, 2, 2], [60.0, 10, 6], [135.0, 26, 8], [205.0, 58, 12],
                    [245.0, 115, 24], [255.0, 180, 70], [255.0, 240, 190]]
  SeaRamp: Ramp = [[3.0, 10, 24], [6.0, 32, 58], [10.0, 62, 92], [24.0, 102, 130],
                   [70.0, 150, 168], [150.0, 205, 208], [240.0, 250, 246]]

  GreyRamp: Ramp = block:         # until a clip has shown its colours
    var grey: Ramp
    for i, c in grey.mpairs:
      for v in c.mitems: v = 255 * i / 6
    grey

  # The tree: change these to match your own string. Sliders do the rest.
  Lights = 900
  Strings = [300, 300, 300]
  StringLength = 15.0             # metres, in all
  TreeHeight = 1.0
  Clumps = [20, 15, 12, 10, 9, 6, 5, 4, 3, 2, 1]    # what divides them evenly
  (GridW, GridH) = (240, 150)     # and the grid behind it, which is blurred anyway
  (ViewW, ViewH) = (640, 400)     # how big it's drawn

type Route = enum
  Nowhere                         # an https page: no way to reach the lights
  Bridge                          # through serve.nim, which speaks UDP
  Pixels                          # living on WLED 16 or later
  Text                            # living on an older WLED

type Dream = object               # a dream file and its name
  name: string
  file, clip: Bytes             # the clip it was made from, if there was one

type Job = enum                   # for each file in turn
  Idle, Loading, Taping, Learning, Sending

type Mode = enum
  Live                          # watching and dreaming
  Recording                     # and into a file as well
  Keeping                       # and from there straight to the tree
  Replaying                     # playing the file back
  Previewing                    # behaving as the firmware does, with no phone

type Stamp = object              # a light's dot in the preview, ready to print
  light, first, last: int       # and which of `prints` are its own
  strength: float

type Dot = object                 # a light as drawn
  x, y: float
  front, on: bool

let
  (outE, srcE, panelE, mixE, say) = ($$"out", $$"src", $$"panel", $$"mix", $$"say")
  (resE, shadesE) = ($$"res", $$"sh")
  grab = newCanvas()
var
  dice = initDice(seed())
  source = FromFire
  how = Dither.None
  where = After
  shades = MaxLevels
  running = not wantsStill()
  warming = true                # racing through its first frames
  touched = false               # hands on the slider: stop moving it
  fromStatic = false            # static was asked for before it was ready
  primed = false                # has a last frame to compare with
  tint = Palette(hue: 300, turn: 130, chroma: 0.2)
  tinted = false                # a generated palette, or the video's own colours
  mixed: Inks
  lo, hi: float                 # the clip's own black and white
  box: Box
  squeezed = false              # dream from a small copy, as the controller would
  copy: Bytes                   # a dream file, as the controller would have it
  copyPlayer: Player
  shelf: seq[Dream]             # dream files, as they'd be on the controller
  shelfFor = 0                  # and how many lights they were made for
  solo: Stage
  soloClip: Bytes
  soloName = ""
  steppedAt = 0.0
  mode = Live
  spool: Tape                    # three bytes a light, in string order
  tapeClock = 0.0               # its time, in ms: often faster than ours
  job = Idle                    # preparing videos for the tree by itself
  jobs: seq[tuple[name: string; file: Picked]]
  jobTries = 0
  onStage = 0                   # how many of them made it
  holds = 0                     # reasons for the controls to wait
  noticeEnds = 0.0
  drawing = 0.0                 # ms a frame takes, watching aside
  jobSince = 0.0
  jobNews: seq[string]
  imageFx, dreamFx = -1         # the controller's effects that can play these
  onTree = false                # is there a controller?
  clipAt = 0.0                  # how far through the clip, in seconds
  loop: Loop
  loopFile: Bytes
  reelFile: Bytes
  reel: Loop                    # a loop opened again, as something to watch
  reelNegative = false          # it was recorded with its dark parts lit
  reelOrder: seq[int]           # which frame to show at each tick
  reelAt = 0
  reelLight: array[LoopInks, float] # how bright each of its colours counts as
  roomKB = 400                  # the biggest file to make
  copySeen = 0                  # how much the box knew when it was made
  show: Show
  ramp: Ramp
  wound = false                 # lights round a tree, or a flat panel
  clump = 1                     # neighbouring lights that act as one pixel
  soft = true                   # or dream on a square grid, and lay that on the tree
  sights: seq[Sight]              # what each light sees of the grid; empty = there isn't one
  stamps: seq[Stamp]
  prints: seq[tuple[at: int; ink: float]]
  gridLeft, gridTop = 0.0       # what of the grid is in view, in dots,
  gridSize = 1.0                # and how big a dot is there
  fingers: seq[tuple[id: int; x, y: float]] # on that view
  held0: tuple[x, y, apart, right, down, zoom: float] # when the last one came or went
  dragged = false
  before, now: seq[Colour]      # the last two steps, to fade between
  through = 1.0                 # how far from one to the other
  wantGrid = false              # look at the grid, not the tree
  srcSeen = true                # the small picture is on the screen
  ticks = 0
  measured: seq[Spot]           # where the camera found the lights
  measuredBroad = 0.0
  trust = false                 # go by that, rather than by the sliders
  found: array[2, seq[Seen]]    # what it saw, from the front and from behind
  fir: Lay                     # the lights, whichever way we know where they are
  mapping = Mapping(above: true, zoom: 1, stretch: 1)
  spin = 0.0                    # turns a minute
  fromAbove = true              # which way the preview is seen
  dots: seq[Dot]
  shape: Shape
  colours: array[3, Picture]    # the same, in colour, for playing it straight
  real: seq[Colour]             # and how that falls on each light
  faithful = true               # play video in its own colours
  negative = false              # light the dark parts
  picture: Picture              # the video, always a rectangle
  light, level: Light           # its brightness at each light, and the dream's
  debt: Debt
  lining = 0                    # 1 = showing where the front is, 2 = a falling ring
  held: seq[Colour]             # what the lights last showed
  route = Nowhere
  small = false                 # an ESP8266: smaller packets
  link: Socket
  queue: seq[Message]           # what's left of the frame being sent
  flying: seq[tuple[at: float; last: bool]] # sent, and not answered yet; is it a frame's last piece?
  lag = 0.0                     # how long an answer takes, in ms
  due = false                   # the next piece goes in a moment
  waiting = false               # for WLED to answer
  leaving = false               # hand the lights back once it has
  failures = 0                  # in a row
  sentAt, heardAt, countedAt = 0.0
  sent = 0                      # frames since `countedAt`
  sending, busy = false         # broadcasting, and a frame still on its way
  last, live, view, next, shown: Frame
  glow: seq[Colour]
  outC, srcC, grabC: Canvas
  outI, srcI: Image

# --- watching ---

proc dreaming(): int = mixE.value.num

proc gridded(): bool =
  ## A loop has a colour for each light, and no picture to put on a grid.
  wound and soft and source != FromLoop

proc frameGrid() =
  ## Fit the picture and all the lights in the view. By how far the lights reach
  ## and not where they are, or it would shake as they turn.
  let
    (w, h) = (picture.w.float, picture.h.float)
    (x, y) = ((0.5 - mapping.right) * w, (0.5 - mapping.down) * h)
  var dx, dy = 0.0
  for i in 0 ..< sights.len:
    if sights[i].dot[0] == Off: continue
    dx = max(dx, abs(sights[i].at[0] * w - x))
    dy = max(dy, abs(sights[i].at[1] * h - y))
  if spin != 0 and mapping.above: (dx, dy) = (max(dx, dy), max(dx, dy))
  let
    (left, right) = (min(0.0, x - dx), max(w, x + dx))
    (top, bottom) = (min(0.0, y - dy), max(h, y + dy))
  gridSize = min(GridW.float / (right - left), GridH.float / (bottom - top))
  gridLeft = (left + right - GridW.float / gridSize) / 2
  gridTop = (top + bottom - GridH.float / gridSize) / 2

proc aim() =
  ## Point every light at the grid.
  sights = if gridded(): fir.sights(mapping, picture.w, picture.h, ($$"blur").value.num / 100) else: @[]
  if sights.len > 0 and fingers.len == 0: frameGrid()

proc playing(): bool =
  ## Showing a clip as it is: no box, no palette.
  source in {FromVideo, FromLoop} and faithful and not tinted and dreaming() == 0

proc fromVideo(): bool =
  if not footage.ready(): return false
  footage.step()
  let
    (w, h) = (picture.w, picture.h)
    (cw, ch) = footage.size()
    s = min(cw / w, ch / h)
    (sw, sh) = (w.float * s, h.float * s)
  grabC.draw(footage.picture(), (cw.float - sw) / 2, (ch.float - sh) / 2, sw, sh, w, h)
  let px = grabC.get(w, h).data
  var histogram: array[256, int]
  for i in 0 ..< w * h:
    let v = 0.3 * px[i * 4].float + 0.59 * px[i * 4 + 1].float + 0.11 * px[i * 4 + 2].float
    picture.cells[i] = v
    for j in 0 .. 2:
      let c = px[i * 4 + j].float
      colours[j].cells[i] = if negative: 255 - c else: c
    inc histogram[min(255, int(v))]
  var (sum, l, u, brightest) = (0, -1, 255, 0)
  for v in 0 .. 255:
    if histogram[v] > 0: brightest = v
  for v in 0 .. 255:
    sum += histogram[v]
    if l < 0 and sum.float > 0.03 * float(w * h): l = v
    if sum.float >= 0.985 * float(w * h):
      u = v
      break
  footage.saw(brightest)
  let ease = if primed: 0.03 else: 1.0
  lo += ease * (l.float - lo)
  hi += ease * (max(l + 12, u).float - hi)
  var
    total: Ramp
    n: array[7, int]
  for i in 0 ..< w * h:
    var v = clamp((picture.cells[i] - lo) / (hi - lo), 0.0, 1.0)
    if negative: v = 1 - v
    picture.cells[i] = v
    let k = min(6, int(v * 7))
    inc n[k]
    for j in 0 .. 2: total[k][j] += colours[j].cells[i]
  for k in 0 .. 6:                                  # learn its colours too
    if n[k] > 0:
      for j in 0 .. 2:
        ramp[k][j] += (if primed: 0.05 else: 1.0) * (total[k][j] / n[k].float - ramp[k][j])
  true

proc openReel() =
  ## Learn a loop's black, white and seven colours, all at once.
  let flip = negative != reelNegative
  reelOrder = @[]
  reelAt = 0
  var
    count: array[LoopInks, int]
    grey: array[LoopInks, float]
    all = 0
  for i, frame in reel.frames:
    for _ in 1 .. max(1, (reel.delays[i] + 2) div 4): reelOrder.add i     # ticks are 1/25 s
    for ink in frame: inc count[ink]
    all += frame.len
  for i, c in reel.palette: grey[i] = 0.3 * c[0].float + 0.59 * c[1].float + 0.11 * c[2].float
  var
    order: seq[int]
    sum = 0
  for i in 0 ..< LoopInks: order.add i
  order.sort(proc(a, b: int): int = cmp(grey[a], grey[b]))
  (lo, hi) = (-1.0, 255.0)
  for i in order:
    sum += count[i]
    if lo < 0 and sum.float > 0.03 * all.float: lo = grey[i]
    if sum.float >= 0.985 * all.float:
      hi = grey[i]
      break
  hi = max(hi, lo + 12)
  var
    total: Ramp
    n: array[7, float]
  for i, v in reelLight.mpairs:
    v = clamp((grey[i] - lo) / (hi - lo), 0.0, 1.0)
    if flip: v = 1 - v
    let k = min(6, int(v * 7))
    n[k] += count[i].float
    for j in 0 .. 2:
      let c = reel.palette[i][j].float
      total[k][j] += count[i].float * (if flip: 255 - c else: c)
  for k in 0 .. 6:
    if n[k] > 0:
      for j in 0 .. 2: ramp[k][j] = total[k][j] / n[k]

proc fromLoop() =
  ## It's already one colour a light, so there's no picture to lay on the tree.
  let frame = reel.frames[reelOrder[reelAt]]
  reelAt = (reelAt + 1) mod reelOrder.len
  var share = newSeq[int](shape.len)                # a pixel is the average of its lights
  for i in 0 ..< shape.len:
    light[i] = 0
    real[i] = [0.0, 0, 0]
  for i, ink in frame:
    let cell = fir.cellOf[i]
    if cell == Off: continue
    inc share[cell]
    light[cell] += reelLight[ink]
    for j in 0 .. 2:
      let c = reel.palette[ink][j].float
      real[cell][j] += (if negative != reelNegative: 255 - c else: c)
  for i, n in share:
    light[i] /= n.float
    for c in real[i].mitems: c /= n.float

const Speeds = [0.1, 0.15, 0.25, 0.35, 0.5, 0.7, 0.85, 1, 1.25, 1.5, 2, 3, 4]

proc pace(): float =
  ## Steps a tick. A video has to be watched at its own speed for ten seconds
  ## before it can go faster, or there'd be nothing to dream from.
  result = if job == Idle: Speeds[($$"speed").value.num] else: 1.0
  if source == FromVideo and box.seen < 250: result = min(result, 1)

proc watch() =
  if source == FromVideo:
    if not fromVideo(): return
  elif source == FromLoop: fromLoop()
  else: show.next(picture, dice)
  if source == FromLoop: discard
  elif wound and sights.len == 0:
    mapping.spun += spin / 60 * 0.04
    fir.cover(picture, mapping, light)
  else: light = picture.cells
  if playing() and source != FromLoop:
    var channel = light
    for j in 0 .. 2:
      if wound and sights.len == 0: fir.cover(colours[j], mapping, channel) else: channel = colours[j].cells
      for i, v in channel: real[i][j] = v
  light.dither(live, box.levels, (if where == Before: how else: Dither.None), shape, debt, dice)
  if primed and (source != FromVideo or pace() <= 1): box.learn(last, live)      # or it learns to skip
  primed = true
  swap(last, live)              # `last` is now the newest frame

# --- showing ---

func reach(s: int): float = (4 + float(s - 2) * 0.4) / 6
  ## With few shades, stop short of white so the top one still has a colour.

proc thinned(): bool = where == After and shades < box.levels

proc brightness(): array[MaxLevels, float] =
  ## How bright each level is, on the scale that dithering goes by.
  for v in 0 ..< box.levels:
    result[v] = v.float / float(box.levels - 1)
    if tinted: result[v] = mixed.blend(tint, result[v] * reach(shades))

proc shadesOf(s: int): Ramp =
  for v in 0 ..< s:
    let t = reach(s) * v.float / float(s - 1)
    if tinted:
      result[v] = encode(if thinned(): mixed.rgb[v] else: tint.colour(t))
    else:
      let i = min(5, int(t * 6))
      for j in 0 .. 2: result[v][j] = ramp[i][j] + (ramp[i + 1][j] - ramp[i][j]) * (t * 6 - i.float)

proc guide(): seq[Colour] =
  ## To check the lights against the real tree. White down the front, dim red
  ## down the back; or a level ring that falls from top to bottom.
  let ring = clock() / 4000 - floor(clock() / 4000)
  for spot in fir.spots:
    let facing = cos(2 * PI * spot.turn)
    result.add(
      if not spot.on: [0.0, 0, 0]
      elif lining == 2: (if abs(spot.down - 1.1 * ring + 0.05) < 0.05: [255.0, 255, 255] else: [0.0, 0, 0])
      elif facing > 0.96: [255.0, 255, 255]
      elif facing < -0.96: [150.0, 0, 0]
      else: [0.0, 0, 0])

proc spread(lit: seq[Colour]): seq[Colour] =
  ## From one colour a pixel to one a light, as they're wired.
  if not wound: return lit
  result = newSeq[Colour](fir.spots.len)
  if sights.len == 0:
    for i, cell in fir.cellOf:
      if cell != Off: result[i] = lit[cell]
  else:
    for i in 0 ..< sights.len:
      template sight: Sight = sights[i]
      if sight.dot[0] == Off: continue
      for k in 0 .. 3:
        for j in 0 .. 2: result[i][j] += sight.share[k] * lit[sight.dot[k]][j]

proc carve() =
  ## Work out once which pixels of the preview each light covers. Drawing them
  ## as circles took a phone longer than all the dreaming.
  stamps = @[]
  prints = @[]
  for front in [false, true]:                       # the far side is fainter
    for i, s in dots:
      if s.front != front or not s.on: continue
      let
        r = if fromAbove: 3.0 elif front: 3.6 else: 2.4
        first = prints.len
      for y in max(0, int(s.y - r)) .. min(ViewH - 1, int(s.y + r + 1)):
        for x in max(0, int(s.x - r)) .. min(ViewW - 1, int(s.x + r + 1)):
          let ink = clamp(r + 0.5 - hypot(x.float + 0.5 - s.x, y.float + 0.5 - s.y), 0.0, 1.0)
          if ink > 0: prints.add (4 * (y * ViewW + x), ink)
      stamps.add Stamp(light: i, first: first, last: prints.len - 1, strength: if front: 1.0 else: 0.3)

proc plot(c: Canvas, img: Image, lit: seq[Colour]) =
  if wound:
    img.blacken
    for s in 0 ..< stamps.len:
      template stamp: Stamp = stamps[s]
      for j in 0 .. 2:
        let v = lit[stamp.light][j] * stamp.strength
        for p in stamp.first .. stamp.last:
          let at = prints[p].at + j
          let ink = v * prints[p].ink
          if ink > img.data[at].float: img.data[at] = ink
  else:
    for i in 0 ..< lit.len:
      for j in 0 .. 2: img.data[i * 4 + j] = lit[i][j]
      img.data[i * 4 + 3] = 255
  c.put(img)

proc showingGrid(): bool =
  wantGrid and sights.len > 0 and mode in {Live, Recording, Keeping}

proc plotGrid(c: Canvas; img: Image; lit: seq[Colour]) =
  ## The soft dots as they are before the tree looks at them, as often as they
  ## repeat, and a speck where each light is looking.
  type Step = object
    a, b: int                                       # the dots either side
    part, here: float
    rim: bool                                       # the edge of the picture itself
  let
    (w, h) = (picture.w, picture.h)
    fade = ($$"blur").value.num / 100
  proc steps(count, most: int; first: float): seq[Step] =
    for i in 0 ..< count:
      let
        dot = first + (i.float + 0.5) / gridSize
        at = dot / most.float
        (a, b, part) = between(at, most, fade, mapping.edge)
      result.add Step(a: a, b: b, part: part, here: within(at, most, mapping.edge),
                      rim: min(abs(dot), abs(dot - most.float)) * gridSize < 0.5)
  let (across, down) = (steps(GridW, w, gridLeft), steps(GridH, h, gridTop))
  img.blacken
  for y in 0 ..< GridH:
    template row: Step = down[y]
    if row.here == 0: continue
    for x in 0 ..< GridW:
      template col: Step = across[x]
      if col.here == 0: continue
      let
        at = 4 * (y * GridW + x)
        here = row.here * col.here
      for j in 0 .. 2:
        img.data[at + j] = here * ((lit[row.a * w + col.a][j] * (1 - col.part) + lit[row.a * w + col.b][j] * col.part) * (1 - row.part) +
                                   (lit[row.b * w + col.a][j] * (1 - col.part) + lit[row.b * w + col.b][j] * col.part) * row.part)
  proc mark(x, y: int; much: float) =
    if x < 0 or y < 0 or x >= GridW or y >= GridH: return
    for j in 0 .. 2:
      let at = 4 * (y * GridW + x) + j
      img.data[at] = 255 * much + (1 - much) * img.data[at].float
  for x in 0 ..< GridW:                             # outline the picture itself
    if across[x].rim:
      for y in max(0, int(-gridTop * gridSize)) ..< min(GridH, int((h.float - gridTop) * gridSize)): mark(x, y, 0.3)
  for y in 0 ..< GridH:
    if down[y].rim:
      for x in max(0, int(-gridLeft * gridSize)) ..< min(GridW, int((w.float - gridLeft) * gridSize)): mark(x, y, 0.3)
  for i in 0 ..< sights.len:
    template sight: Sight = sights[i]
    if sight.dot[0] != Off:
      mark(int((sight.at[0] * w.float - gridLeft) * gridSize), int((sight.at[1] * h.float - gridTop) * gridSize), 0.35)
  c.put(img)

proc colouring(f: Frame): seq[Colour] =
  ## The colour of every pixel, dithered if need be.
  let thin = thinned()
  if thin:
    let bright = brightness()
    for i, v in f: level[i] = bright[v]
    level.dither(shown, shades, how, shape, debt, dice)
  let pal = shadesOf(if thin: shades else: box.levels)
  result = newSeq[Colour](f.len)
  for i in 0 ..< f.len:
    result[i] = if playing(): real[i] else: pal[if thin: shown[i] else: f[i]]

proc paint(c: Canvas; img: Image; pixels: seq[Colour]; ease = 0.0): seq[Colour] {.discardable.} =
  ## `ease` fades between frames, like an LED's afterglow: 1 = no fade, 0 = off.
  var lit = pixels
  if ease > 0:
    for i in 0 ..< lit.len:
      for j in 0 .. 2: glow[i][j] += ease * (lit[i][j] - glow[i][j])
      lit[i] = glow[i]
  let grid = ease > 0 and showingGrid()              # only in the big picture
  if grid and (ticks mod 2 == 0 or not running): c.plotGrid(img, lit)     # it takes longer to draw
  lit = if lining > 0 and wound and ease > 0: guide() else: lit.spread
  if not grid: c.plot(img, lit)
  lit

proc bytes(lit: seq[Colour]; linear: bool): Bytes =
  result = newSeq[uint8](lit.len * 3)
  for i, colour in lit:
    for j in 0 .. 2:
      let v = colour[j] / 255
      result[i * 3 + j] = uint8(int(255 * (if linear: pow(v, 2.2) else: v) + 0.5))

proc bytes(lit: seq[Colour]): Bytes = lit.bytes(($$"linear").checked)

proc air(text: string) = ($$"air").textContent = cstring(text)

proc toBridge(lit: seq[Colour]) =
  if busy: return                                   # late frames are dropped, not queued
  busy = true
  post(($$"to").value, lit.bytes.raw) do (trouble: cstring):
    busy = false
    if sending:
      if trouble == "": air "Sending " & $lit.len & " lights."
      else: air "Can't reach it: " & $trouble

const
  Ahead = 3                     # pieces on their way at once: more might not fit WLED's memory
  Apart = 12                    # ms between them

proc sendNext() =
  ## Send a piece of the frame, with a ping behind it: WLED's pong says it has
  ## landed, and its other replies can be a second late. A slow network can take
  ## 100 ms to bring one, so don't wait for each. But keep them apart, because
  ## two pieces at once can share a network packet, and WLED drops those.
  if queue.len == 0 or flying.len >= Ahead or link.isNil or link.readyState != 1: return
  let early = Apart - int(clock() - sentAt)
  if early > 0:
    if not due:
      due = true
      later(proc() = (due = false; sendNext()), early)
    return
  link.send(queue[0])
  link.send(cstring(ping))
  queue.delete(0)
  sentAt = clock()
  flying.add (at: sentAt, last: queue.len == 0)
  sendNext()

proc handBack() =
  ## Let WLED go back to its own effects, and let go of the connection. A
  ## phone puts hidden pages to sleep, and a controller still talking to a
  ## sleeping page runs out of memory.
  queue = @[]
  flying = @[]
  if not link.isNil:
    link.close()
    link = nil
  if route == Text:
    if waiting: leaving = true                      # one thing at a time
    else:
      leaving = false
      tellWled(cstring(jsonDone), proc(trouble: cstring) = discard)
  else: waiting = false

proc landed() =
  ## A whole frame has arrived. Count it, and say how it's going.
  waiting = false
  failures = 0
  if leaving:
    handBack()
    return
  inc sent
  let since = clock() - countedAt
  if since > 1000 and sending:
    let rate = $int(1000 * sent.float / since + 0.5) & " frames a second"
    air "Sending " & $held.len & " lights, " & rate &
        (if route == Text: ". WLED 16 would be faster."
         elif lag > 50: ". WLED takes " & $int(lag) & " ms to answer: ticking Disable WiFi sleep in its WiFi settings may help."
         else: ".")
    sent = 0
    countedAt = clock()

proc answered() =
  heardAt = clock()
  if flying.len == 0: return                        # we'd given up on that one
  lag += 0.1 * (heardAt - flying[0].at - lag)
  let last = flying[0].last
  flying.delete(0)
  if last: landed()
  sendNext()

proc toOld(lit: seq[Colour]) =
  # Late frames are dropped, not queued. A short rest after each one leaves the
  # controller time for everything else, and trouble means a much longer rest.
  let rest = if failures > 0: 3000.0 else: 40.0
  if waiting or clock() - sentAt < rest: return
  waiting = true
  tellWled(cstring(json(lit.bytes))) do (trouble: cstring):
    sentAt = clock()
    if trouble == "": landed()
    else:
      waiting = false
      leaving = false
      inc failures
      if failures >= 5:
        sending = false
        ($$"send").pressed(false)
        air "Stopped: WLED isn't answering (" & $trouble & "). Give it a minute, or restart it."
      elif sending: air "No luck (" & $trouble & "). Trying again shortly."

proc toHost(lit: seq[Colour]) =
  if link.isNil or link.readyState > 1:
    if clock() - sentAt > 2000:
      sentAt = clock()
      air(if link.isNil: "Connecting." else: "Lost the lights. Trying again.")
      queue = @[]
      flying = @[]
      link = open(answered)
    return
  if link.readyState != 1: return
  if clock() - max(sentAt, heardAt) > 1500:         # it has gone quiet: start afresh
    queue = @[]
    flying = @[]
  if queue.len > 0 or flying.len >= Ahead: return   # still busy, so skip this frame
  for packet in ddp(lit.bytes, small): queue.add packet.raw.message
  sendNext()

proc recording(): bool = mode in {Recording, Keeping}

proc realTime(): bool =
  ## Watching something that takes as long as it takes. All else can hurry.
  source == FromVideo and dreaming() < 100

proc broadcast(lit: seq[Colour]) =
  if not sending or hidden() or (recording() and not realTime()): return
  case route
  of Nowhere: discard
  of Bridge: toBridge(lit)
  of Pixels: toHost(lit)
  of Text: toOld(lit)

proc notice(text: string) =
  ## Say something, and leave it there long enough to read.
  say.textContent = cstring(text)
  noticeEnds = clock() + 6000

proc tell() =
  if clock() < noticeEnds: return
  let n = $box.seen.pretty
  say.textContent = cstring(
    if source == FromVideo and footage.stuck(): "Your phone isn't playing the video. Press play on it above. (" & footage.story() & ")"
    elif source == FromVideo and not primed: "Opening the video."
    elif warming: "Watching. " & n & " frames so far."
    elif source == FromVideo and footage.isStill():
      if dreaming() == 0: "Showing your picture."
      else: "Your picture doesn't move, so a dream of it hardly does either. Spin moves the lights over it."
    elif dreaming() == 100: "Cable out. It is running on " & n & " remembered frames."
    elif dreaming() == 0: "Showing the video as it comes in. " & n & " frames watched."
    else: "Part video, part dice. " & n & " frames watched.")
  let stuck = source == FromVideo and footage.stuck()
  panelE.toggle("ask", stuck)                       # bring the real player to the front
  ($$"vid").controls(stuck)
  srcE.style.opacity = if dreaming() == 100 and not warming: "0.3" else: "1"

proc glide() =
  var timer: Timer
  let since = source
  proc nudge() =
    if source != since or touched or warming or dreaming() >= 100: stop(timer)
    elif running: mixE.value = cstring($(dreaming() + 2))
  timer = every(nudge, 50)

proc makeCopy() =
  ## Pack the dream into a file, colours and all, and play it from there.
  var look = Look(fps: 25)
  if sights.len > 0:                                 # the controller can't blend them yet
    for s in sights: look.cellOf.add s.nearest
  elif wound: look.cellOf = fir.cellOf
  else:
    for i in 0 ..< shape.len: look.cellOf.add i
  if thinned():
    look.shades = shades
    look.dither = how
    look.bright = brightness()
  for v, c in shadesOf(if thinned(): shades else: box.levels):
    for j in 0 .. 2: look.colours[v][j] = uint8(clamp(c[j], 0.0, 255.0))
  if source == FromLoop:
    look.clipSize = reelFile.len
    for i, v in reelLight: look.levelOf[i] = min(box.levels - 1, int(v * box.levels.float))
  copy = box.squeeze(($$"budget").value.num * 1000).pack(shape, look)
  copyPlayer.dice = initDice(seed())
  discard copyPlayer.open(copy)
  copySeen = box.seen
  ($$"size").textContent = cstring("Dreaming from " & formatFloat(copy.len / 1000, ffDecimal, 1) & " KB.")

proc dreamFromStatic() =
  fromStatic = false
  mixE.value = "100"
  view.noise(dice, box.levels)

proc step(look: bool) =
  ## One step of whatever it's doing. `look` = take in the source as well.
  let cableOut = dreaming() == 100 and not warming
  if look and not cableOut:
    watch()
    if warming:
      let
        goal = clamp(1200 * 2560 div shape.len, 500, 2000)
        spare = clamp(32 - drawing, 4, 28)          # or a slow phone sends half as many frames
        t = clock()
      while box.seen < goal and clock() - t < spare: watch()
      if box.seen >= goal:
        warming = false
        if fromStatic: dreamFromStatic()
        elif not touched: glide()
  if warming or dreaming() == 0 or box.seen == 0:
    for i, v in last: next[i] = v
  else:
    let mix = if cableOut: 0.0 else: pow(1 - dreaming() / 100, 2.5)
    if squeezed:
      if copySeen == 0 or box.seen > copySeen + copySeen div 4: makeCopy()
      copyPlayer.dream(copy, view, next, last, mix)
    else: box.dream(view, next, last, mix, dice)
  swap(view, next)

proc between(a, b: seq[Colour]; part: float): seq[Colour] =
  if part >= 1 or a.len != b.len: return b
  result = newSeq[Colour](b.len)
  for i in 0 ..< b.len:
    for j in 0 .. 2: result[i][j] = a[i][j] + part * (b[i][j] - a[i][j])

proc tick() =
  ## 25 times a second. A slow dream takes several of these to a step, and the
  ## picture fades from each step to the next. A fast one takes several steps.
  inc ticks
  if sights.len > 0 and spin != 0:
    mapping.spun += spin / 60 * 0.04
    aim()
  let speed = if warming: 1.0 else: pace()
  footage.play(speed)
  through += speed
  var steps = 0
  while through > 1.000001:
    through -= 1
    step(look = steps == 0 or source != FromVideo)  # a video goes faster by itself
    inc steps
  let began = clock()
  if steps > 0 or now.len != view.len: (before, now) = (now, colouring(view))
  held = paint(outC, outI, between(before, now, through), 0.55)
  broadcast held
  if dreaming() < 100 or warming:
    if srcSeen and ticks mod 3 == 0: paint(srcC, srcI, colouring(last))     # small, and it needn't be smooth
  tell()
  drawing += 0.1 * (clock() - began - drawing)

# --- recording a loop ---

proc tapeSay(text: string) = ($$"tapeSay").textContent = cstring(text)

proc fitView() =
  ## The big picture's size depends on what it's showing.
  let
    grid = showingGrid()
    (w, h) = if grid: (GridW, GridH) elif wound: (ViewW, ViewH) else: (picture.w, picture.h)
  panelE.toggle("smooth", grid)
  ($$"views").hidden = sights.len == 0
  ($$"asGrid").pressed(wantGrid)
  ($$"asTree").pressed(not wantGrid)
  if not outC.isNil and outE.width == w and outE.height == h: return
  outE.width = w
  outE.height = h
  outC = outE.canvas
  outI = outC.image(w, h)

proc go(to: Mode) =
  ## One thing at a time: whatever it was doing, it stops.
  mode = to
  fitView()
  if not recording(): spool = Tape()
  steppedAt = clock()
  soloName = ""
  ($$"tape").textContent = if recording(): "Stop" else: "Record"
  ($$"keepOn").enable(to != Keeping)
  ($$"again").pressed(to == Replaying)
  ($$"solo").hidden = to != Previewing
  ($$"preview").textContent = if to == Previewing: "Back to the page" else: "Preview it by itself"

proc keepSay(text: string) = ($$"keepSay").textContent = cstring(text)
proc playAlone(name: string; file: Bytes; done: proc(trouble: string))

proc cut() =
  ## Stop recording, and make the file.
  let
    once = realTime()                                   # a clip has its own ending
    keeping = mode == Keeping
  let (w, h) = if wound: sides(Lights) else: (picture.w, picture.h)
  let kept = spool.keep(w, h, room = roomKB * 1000, seam = if once: 0 else: 25, shorten = keeping)
  go Live
  if kept.file.len == 0:
    if keeping: keepSay "Nothing was recorded. Try again?" else: tapeSay "Nothing was recorded. Try again?"
    return
  loop = kept.loop
  loopFile = kept.file
  ($$"taped").hidden = false
  let about = formatFloat(kept.seconds, ffDecimal, 1) & " seconds, " & $loop.frames.len & " frames, " &
    $((loopFile.len + 999) div 1000) & " KB"
  let big = loopFile.len > roomKB * 1000
  tapeSay about & (if big: ". That's too big for the controller: record less." else: ".")
  go Replaying
  if keeping:
    if big: keepSay "It's too big for the space left. Delete something at /edit."
    else:
      keepSay "Sending it."
      playAlone("kept", loopFile) do (trouble: string):
        keepSay(if trouble != "": trouble else: "The tree is going by itself now, round and round: " & about &
          ". You can close this page. Its sliders do nothing until you press this again, or Broadcast.")

proc goLive(why = "") =
  ## Back to the picture as it comes. `why` is for whoever was recording.
  case mode
  of Recording: tapeSay why
  of Keeping: keepSay(if why == "": "Stopped." else: why)
  else: discard
  go Live

proc record() =
  ## Called after every frame that's drawn.
  if not recording() or warming or (source == FromVideo and not footage.settled()): return
  let
    longest = if job == Taping or (mode == Keeping and realTime()): 60.0 elif mode == Keeping: 40.0 else: ($$"longest").value.num.float
    looped = source == FromVideo and footage.time() < clipAt
  clipAt = footage.time()
  if realTime(): tapeClock = clock()
  else: tapeClock += 40
  if not looped: spool.add(held.bytes(linear = false), tapeClock)
  if looped or spool.seconds > longest: cut()
  else:
    let said = "Recording: " & $int(spool.seconds) & " seconds."
    if mode == Keeping: keepSay said else: tapeSay said

proc playLoop() =
  ## The recording, from the file's own palette, as WLED would show it.
  var total = 0
  for d in loop.delays: total += d
  var
    at = int((clock() - steppedAt) / 10) mod total
    i = 0
  while at >= loop.delays[i]:
    at -= loop.delays[i]
    inc i
  let frame = loop.frames[i]
  var lit = newSeq[Colour](frame.len)
  for k, v in frame:
    for j in 0 .. 2: lit[k][j] = loop.palette[v][j].float
  outC.plot(outI, lit)
  held = lit
  broadcast held

# --- controls ---

proc swatches() =
  if tinted: mixed = tint.inks(shades, reach(shades))
  let s = if thinned(): shades else: box.levels
  let pal = shadesOf(s)
  for i, e in ($$"inks").all("i"):
    e.toggle("off", i >= s)
    if i < s: e.fill(pal[i][0], pal[i][1], pal[i][2])
  ($$"own").pressed(not tinted)
  for path in Path:                                 # every kind, on the same settings
    var
      p = tint
      css = "linear-gradient(90deg"
    p.path = path
    for i in 0 .. 32:
      let c = encode(p.colour(i / 32))
      css.add ",rgb(" & $int(c[0]) & " " & $int(c[1]) & " " & $int(c[2]) & ")"
    let button = $$cstring($path)
    button.pressed(tinted and tint.path == path)
    for strip in button.all("i"): strip.paintStrip(cstring(css & ")"))
  ($$"hue").enable(tint.path != Temper)
  ($$"turn").enable(tint.path != Temper)
  ($$"hue").value = cstring($int(tint.hue))
  ($$"turn").value = cstring($int(tint.turn))
  ($$"chroma").value = cstring($int(tint.chroma * 1000))
  ($$"hueV").textContent = cstring($int(tint.hue) & "°")
  ($$"turnV").textContent = cstring($int(tint.turn) & "°")
  ($$"chromaV").textContent = cstring($int(100 * tint.chroma / MaxChroma) & "%")

proc cable() =
  tell()
  footage.want(source == FromVideo and running and dreaming() < 100)

proc start() =                                      # forget everything, watch again
  goLive()
  box = newBox(shape, if where == Before: shades else: MaxLevels)
  copySeen = 0
  primed = false
  warming = source != FromVideo
  ramp = case source
    of FromFire: FireRamp
    of FromSea: SeaRamp
    of FromVideo, FromLoop: GreyRamp
  if source == FromLoop: openReel()
  if source == FromVideo: mixE.value = "0"
  elif source == FromLoop:
    watch()
    for i, v in last: view[i] = v
  else:
    show = initShow(if source == FromFire: Fire else: Sea)
    for _ in 1 .. 150: show.next(picture, dice)
    watch()
    for i, v in last: view[i] = v
  swatches()
  cable()

proc redraw() =
  ## After a change of colours or dither. Playback has those baked in, so go
  ## back to the live picture.
  if mode == Previewing: go Live
  if mode == Replaying:
    go Live
    tapeSay "Back to the live picture, to show the change. Record again to keep it."
  swatches()
  if not running:
    now = colouring(view)
    held = paint(outC, outI, now, 1)
    tell()

proc grain() = panelE.toggle("bare", wound or outE.clientWidth / outE.width < 4)

proc measure() =
  ## Read the sliders and work out where every light is.
  let model = initTree(Lights, StringLength, ($$"turns").value.num / 10, ($$"taper").value.num / 10,
                       ($$"twist").value.num / 360)
  if trust:
    var
      spots = measured
      at = 0
    for s, count in Strings:                        # which ends are off the tree is up to you
      let (a, b) = (($$cstring("off" & $s & "a")).value.num, ($$cstring("off" & $s & "b")).value.num)
      ($$cstring("off" & $s & "aV")).textContent = cstring($a)
      ($$cstring("off" & $s & "bV")).textContent = cstring($b)
      for i in 0 ..< count: spots[at + i].on = i >= a and i < count - b and measured[at + i].radius > 0
      at += count
    fir = initLay(spots, Strings, clump, measuredBroad)
    if fir.cells.len == 0: fir = initLay(measured, Strings, clump, measuredBroad)     # not every last one
  else: fir = initLay(model.spots(($$"base").checked), Strings, clump, model.width / 2 / TreeHeight)
  dots = @[]
  for spot in fir.spots:
    let angle = 2 * PI * spot.turn
    var dot = Dot(front: fromAbove or cos(angle) >= 0, on: spot.on)
    if fromAbove:
      dot.x = ViewW / 2 + 185 * spot.radius * sin(angle)
      dot.y = ViewH / 2 + 185 * spot.radius * cos(angle)
    else:
      let r = spot.radius * fir.broad * 330
      dot.x = ViewW / 2 + r * sin(angle)
      dot.y = 30 + spot.down * 330 + 0.12 * r * cos(angle)
    dots.add dot
  carve()
  mapping.zoom = ($$"zoom").value.num / 100
  mapping.stretch = ($$"stretch").value.num / 100
  mapping.right = ($$"right").value.num / 100
  mapping.down = ($$"down").value.num / 100
  mapping.open = ($$"open").value.num / 100
  spin = ($$"spin").value.num / 2
  if spin == 0: mapping.spun = 0
  for id in [cstring"zoom", "stretch", "right", "down", "open"]:
    ($$cstring($id & "V")).textContent = cstring($($$id).value & "%")
  ($$"spinV").textContent = cstring($spin & " a minute")
  ($$"open").enable(mapping.above)
  ($$"over").pressed(mapping.above)
  ($$"round").pressed(not mapping.above)
  ($$"top").pressed(fromAbove)
  ($$"side").pressed(not fromAbove)
  ($$"turnsV").textContent = cstring($(($$"turns").value.num / 10))
  ($$"taperV").textContent = cstring($(($$"taper").value.num / 10))
  ($$"twistV").textContent = cstring($(($$"twist").value) & "°")
  ($$"width").textContent = cstring($int(100 * model.width + 0.5) & " cm")

proc layout() =                                     # after a change of size or shape
  var
    w = if gridded(): ($$"grid").value.num elif wound: 64 else: resE.value.num
    h = w * 5 div 8
  let (cw, ch) = footage.size()
  if wound and source == FromVideo and cw > 0:      # keep all of a clip
    let long = if gridded(): w else: 96
    w = max(4, long * cw div max(cw, ch))
    h = max(4, long * ch div max(cw, ch))
  picture = initPicture(w, h)
  for c in colours.mitems: c = picture
  if wound: measure()
  aim()
  shape = if wound and sights.len == 0: fir.shape else: panel(w, h)
  light = newSeq[float](shape.len)
  level = light
  last = newSeq[uint8](shape.len)
  live = last
  view = last
  next = last
  shown = last
  debt = @[]
  let lights = if wound: Lights else: shape.len
  if lights != shelfFor:
    shelfFor = lights
    shelf = @[]
  ($$"taped").hidden = true
  glow = newSeq[Colour](shape.len)
  real = glow
  grab.width = w
  grab.height = h
  srcE.width = if wound: ViewW else: w
  srcE.height = if wound: ViewH else: h
  fitView()
  srcC = srcE.canvas
  grabC = grab.canvas
  srcI = srcC.image(srcE.width, srcE.height)
  panelE.setVar("--w", w)
  panelE.setVar("--h", h)
  ($$"resBox").hidden = wound
  ($$"dots").hidden = not wound
  ($$"clumpBox").hidden = not wound or gridded()
  ($$"gridBox").hidden = not gridded()
  ($$"blurBox").hidden = not gridded()
  grain()

proc refit() =
  ## The lights or the picture have moved. A grid doesn't mind, it's only seen
  ## from elsewhere. Otherwise its neighbours have changed, so start again.
  if sights.len > 0:
    measure()
    aim()
  else:
    layout()
    start()
  redraw()

proc nudge() =
  ## A slider is on its way. If that adds or takes lights, all else must follow.
  measure()
  if sights.len > 0: aim()
  elif wound and fir.shape.len != shape.len:
    layout()
    start()
  redraw()

proc run(yes: bool) =
  goLive()
  running = yes
  ($$"play").textContent = if yes: "Pause" else: "Play"
  cable()

proc press(group: El, value: cstring) =
  for b in group.all("button"): b.pressed(b.value == value)

proc choose(s: Source) =
  source = s
  if gridded() != (sights.len > 0): layout()
  touched = s == FromLoop                           # leave the slider alone
  fromStatic = false
  mixE.value = "0"
  ($$"fire").pressed(s == FromFire)
  ($$"sea").pressed(s == FromSea)
  ($$"fileL").toggle("on", s == FromVideo)
  ($$"clip").hidden = s notin {FromVideo, FromLoop}
  if s != FromLoop: ($$"saved").press("")
  start()

proc label() =
  ($$"resV").textContent = cstring(
    $resE.value & " × " & $(resE.value.num * 5 div 8))
  let size = Clumps[($$"clump").value.num]
  ($$"clumpV").textContent = cstring($(Lights div size) & " pixels" &
    (if size > 1: ", " & $size & " lights each" else: ""))
  ($$"shV").textContent = shadesE.value
  ($$"gridV").textContent = ($$"grid").value
  ($$"blurV").textContent = cstring($($$"blur").value & "%")

($$"fire").on("click", proc(e: Ev) = (choose(FromFire); run(true)))
($$"sea").on("click", proc(e: Ev) = (choose(FromSea); run(true)))
($$"play").on("click", proc(e: Ev) = run(not running))
($$"noise").on("click", proc(e: Ev) =
  touched = true
  if warming: fromStatic = true else: dreamFromStatic()
  run(true))
proc openClip(f: Picked; done: proc(ok: bool)) =
  primed = false
  footage.open(f) do (ok: bool):
    if ok:
      if wound:
        source = FromVideo                          # to its shape, not the last one's
        layout()
      choose(FromVideo)
      run(true)
    done(ok)

for id in [cstring"file", "many", "filmFront", "filmBack"]:
  ($$id).on("click", proc(e: Ev) =
    e.target.value = ""                             # so the same one can be picked again
    footage.aboutToPick())
($$"file").on("change", proc(e: Ev) =
  let f = e.target.files.first
  if f.isNil: return
  openClip(f) do (ok: bool):
    if not ok: notice "This browser can't read that picture.")
footage.begin($$"vid",
  onSize = proc() = (if source == FromVideo and wound: (layout(); start())),
  onBad = proc() =
    if source == FromVideo:
      choose(FromFire)
      run(false)
      notice "This browser can't play that clip. Try an MP4. (" & footage.story() & ")")
($$"faithful").on("click", proc(e: Ev) =
  faithful = not faithful
  ($$"faithful").pressed(faithful))
($$"negative").on("click", proc(e: Ev) =
  negative = not negative
  ($$"negative").pressed(negative)
  start())
mixE.on("input", proc(e: Ev) =
  touched = true
  if mode == Replaying: go Live
  cable())
proc onView(e: Ev): (float, float) =
  ## Where on the big picture's canvas.
  let r = outE.rect
  ((e.clientX - r.left) / r.width * outE.width.float, (e.clientY - r.top) / r.height * outE.height.float)

proc throwLight(x, y: float) =
  let near = outE.width / 16
  for i in 0 ..< shape.len:
    if not wound and hypot(shape.x[i].float - x, shape.y[i].float - y) <= near:
      view[i] = uint8(box.levels - 1)
  if showingGrid():
    for i in 0 ..< shape.len:
      if hypot((shape.x[i].float + 0.5 - gridLeft) * gridSize - x, (shape.y[i].float + 0.5 - gridTop) * gridSize - y) <= near:
        view[i] = uint8(box.levels - 1)
  elif wound:
    for i, dot in dots:
      if dot.on and dot.front and hypot(dot.x - x, dot.y - y) <= near:
        let cell = if sights.len > 0: sights[i].nearest else: fir.cellOf[i]
        if cell != Off: view[cell] = uint8(box.levels - 1)
  redraw()

proc grip(): (float, float, float) =
  ## The middle of the fingers, and how far apart they are.
  let (a, b) = (fingers[0], fingers[^1])
  ((a.x + b.x) / 2, (a.y + b.y) / 2, hypot(a.x - b.x, a.y - b.y))

proc takeHold() =
  ## A finger came or went: measure from here.
  if fingers.len == 0: return
  let (x, y, apart) = grip()
  held0 = (x, y, apart, ($$"right").value.num.float, ($$"down").value.num.float, ($$"zoom").value.num.float)

panelE.on("pointerdown", proc(e: Ev) =              # move the lights, or throw in some light
  let (x, y) = onView(e)
  if not showingGrid():
    throwLight(x, y)
    return
  if fingers.len == 2: return
  if fingers.len == 0: dragged = false
  fingers.add (e.pointerId, x, y)
  takeHold())
panelE.on("pointermove", proc(e: Ev) =
  for f in fingers.mitems:
    if f.id == e.pointerId: (f.x, f.y) = onView(e)
  if fingers.len == 0 or not showingGrid(): return
  let (x, y, apart) = grip()
  if not dragged and fingers.len == 1 and hypot(x - held0.x, y - held0.y) < 4: return
  dragged = true
  ($$"right").value = cstring($int(round(held0.right - 100 * (x - held0.x) / gridSize / picture.w.float)))
  ($$"down").value = cstring($int(round(held0.down - 100 * (y - held0.y) / gridSize / picture.h.float)))
  if fingers.len == 2 and apart > 1:                # further apart, more of the picture on the tree
    ($$"zoom").value = cstring($int(round(held0.zoom * held0.apart / apart)))
  nudge())
proc letGo(e: Ev; tap: bool) =
  let count = fingers.len
  fingers.keepItIf(it.id != e.pointerId)
  if fingers.len == count: return
  takeHold()
  if fingers.len > 0: return
  if dragged:
    for id in [cstring"right", "down", "zoom"]: keep(id, ($$id).value)
    refit()
  elif tap and showingGrid():
    let (x, y) = onView(e)
    throwLight(x, y)
panelE.on("pointerup", proc(e: Ev) = letGo(e, true))
panelE.on("pointercancel", proc(e: Ev) = letGo(e, false))
panelE.on("pointerleave", proc(e: Ev) = letGo(e, false))
resE.on("input", proc(e: Ev) = label())
let saved = kept("clump")
if saved != "": ($$"clump").value = saved
clump = Clumps[($$"clump").value.num]
($$"clump").on("input", proc(e: Ev) = label())
($$"clump").on("change", proc(e: Ev) =
  keep("clump", ($$"clump").value)
  clump = Clumps[($$"clump").value.num]
  layout()
  start()
  redraw())
soft = kept("soft") != "no"
for id in [cstring"grid", "blur"]:
  let saved = kept(id)
  if saved != "": ($$id).value = saved
  ($$id).on("input", proc(e: Ev) = label())
($$"grid").on("change", proc(e: Ev) =
  keep("grid", ($$"grid").value)
  layout()
  start()
  redraw())
($$"blur").on("input", proc(e: Ev) =
  keep("blur", ($$"blur").value)
  aim()
  redraw())
for yes in [false, true]:
  capture yes:
    ($$(if yes: cstring"soft" else: "hard")).pressed(soft == yes)
    ($$(if yes: cstring"soft" else: "hard")).on("click", proc(e: Ev) =
      soft = yes
      keep("soft", if yes: cstring"yes" else: "no")
      ($$"soft").pressed(soft)
      ($$"hard").pressed(not soft)
      layout()
      start()
      redraw())
for yes in [false, true]:
  capture yes:
    ($$(if yes: cstring"asGrid" else: "asTree")).on("click", proc(e: Ev) =
      wantGrid = yes
      fitView()
      redraw())
if kept("speed") != "": ($$"speed").value = kept("speed")
proc speedSay() = ($$"speedV").textContent = cstring($Speeds[($$"speed").value.num] & "x")
speedSay()
($$"speed").on("input", proc(e: Ev) =
  keep("speed", ($$"speed").value)
  speedSay())
srcE.whenSeen(proc(yes: bool) = srcSeen = yes)
resE.on("change", proc(e: Ev) = (layout(); start(); redraw()))
shadesE.on("input", proc(e: Ev) =
  shades = shadesE.value.num
  label()
  if where == After: redraw())
shadesE.on("change", proc(e: Ev) =
  if where == Before: (start(); redraw()))
for b in ($$"how").all("button"):
  b.on("click", proc(e: Ev) =
    for d in Dither:
      if cstring($d) == e.target.value: how = d
    press($$"how", e.target.value)
    if how != Dither.None and where == After and shades == MaxLevels:
      shades = 2                                    # seven shades leave nothing to dither
      shadesE.value = "2"
      label()
    if where == Before: start()
    redraw())
for b in ($$"where").all("button"):
  b.on("click", proc(e: Ev) =
    where = if e.target.value == "before": Before else: After
    press($$"where", e.target.value)
    start()
    redraw())
($$"own").on("click", proc(e: Ev) = (tinted = false; redraw()))
($$"another").on("click", proc(e: Ev) = (tint = tint.another(dice); tinted = true; redraw()))
for id in [cstring"hue", "turn", "chroma"]:
  ($$id).on("input", proc(e: Ev) =
    tint = Palette(path: tint.path, hue: ($$"hue").value.num.float, turn: ($$"turn").value.num.float,
                   chroma: ($$"chroma").value.num / 1000)
    tinted = true
    redraw())
for path in Path:
  capture path:
    ($$cstring($path)).on("click", proc(e: Ev) =
      tint.path = path
      tinted = true
      redraw())
for tied in [false, true]:
  capture tied:
    ($$(if tied: cstring"wound" else: "flat")).on("click", proc(e: Ev) =
      wound = tied
      ($$"wound").pressed(wound)
      ($$"flat").pressed(not wound)
      ($$"fit").hidden = not wound
      if not wound and source == FromLoop: choose(FromFire)     # it only fits the tree
      layout()
      label()
      start()
      redraw())
const Tweaks = [cstring"turns", "taper", "twist", "zoom", "stretch", "right", "down", "open", "spin"]
for id in Tweaks:
  let saved = kept(id)
  if saved != "": ($$id).value = saved
  capture id:
    ($$id).on("input", proc(e: Ev) = nudge())
    ($$id).on("change", proc(e: Ev) = (keep(id, ($$id).value); refit()))
if kept("round") == "yes": mapping.above = false
if kept("base") == "no": ($$"base").checked = false
($$"base").on("change", proc(e: Ev) =
  keep("base", if ($$"base").checked: cstring"yes" else: "no")
  refit())
($$"reset").on("click", proc(e: Ev) =
  for id in Tweaks:
    ($$id).value = ($$id).defaultValue
    keep(id, "")
  refit())
for above in [false, true]:
  capture above:
    ($$(if above: cstring"over" else: "round")).on("click", proc(e: Ev) =
      mapping.above = above
      fromAbove = above
      keep("round", if above: cstring"no" else: "yes")
      refit())
    ($$(if above: cstring"top" else: "side")).on("click", proc(e: Ev) =
      fromAbove = above
      measure()
      redraw())
fromAbove = mapping.above
proc pastEdge(id: string) =
  mapping.edge = parseEnum[Rim](id, Mirrored)
  for b in ($$"edge").all("button"): b.pressed($b.value == $mapping.edge)
pastEdge $kept("edge")
for b in ($$"edge").all("button"):
  b.on("click", proc(e: Ev) =
    pastEdge $e.target.value
    keep("edge", e.target.value)
    refit())
($$"line").on("click", proc(e: Ev) =
  lining = if lining == 1: 0 else: 1
  ($$"line").pressed(lining == 1)
  ($$"ring").pressed(false)
  redraw())
($$"ring").on("click", proc(e: Ev) =
  lining = if lining == 2: 0 else: 2
  ($$"line").pressed(false)
  ($$"ring").pressed(lining == 2)
  redraw())
proc reopen(name: cstring) =
  ## Watch a loop that's already on the tree.
  tapeSay "Fetching " & $name & "."
  fetchBytes(cstring("/" & $name)) do (file: Bytes):
    let found = file.opened
    if found.frames.len == 0 or found.width * found.height != Lights:
      tapeSay $name & " wasn't made by this page, so it can't be opened here."
      return
    if not wound: ($$"wound").click()
    reel = found
    reelFile = file
    reelNegative = false
    choose(FromLoop)
    ($$"saved").press(name)
    ($$"loop").value = cstring(($name)[0 .. ^5])
    tapeSay ""
    run(true)

proc listLoops() =
  loops do (names: seq[cstring]):
    ($$"savedBox").hidden = names.len == 0
    ($$"saved").empty()
    for name in names:
      ($$"saved").addButton(name, cstring(($name)[0 .. ^5]), proc(e: Ev) = reopen(e.target.value))

proc roomFor(freeKB: int) = roomKB = clamp(freeKB - 100, 0, 400)     # leave some for its settings

proc playState(fx: int; name: string; dreaming: int): cstring =
  if fx < 0: ""                                     # nothing there to play it
  else: cstring("{\"on\":true,\"seg\":{\"id\":0,\"frz\":false,\"grp\":1,\"fx\":" & $fx &
    ",\"sx\":128,\"ix\":0,\"c1\":" & $(dreaming * 255 div 100) & ",\"n\":\"" & name & "\"}}")
proc loopState(name: string): cstring = playState(imageFx, name & ".gif", 0)
proc dreamState(name: string; dreaming: int): cstring = playState(dreamFx, name, dreaming)

proc stopSending() =
  ## The tree can't take our frames and play by itself too.
  if sending:
    sending = false
    handBack()
    ($$"send").pressed(false)
    air "Not sending."

proc hold(why: string; canStop = false) =
  ## A long job owns the page. The other controls wait, or they'd pull its
  ## picture out from under it.
  inc holds
  freeze(true)
  ($$"busy").hidden = false
  ($$"busySay").textContent = cstring(why)
  ($$"busyStop").hidden = not canStop

proc release() =
  dec holds
  if holds > 0: return
  freeze(false)
  ($$"busy").hidden = true

proc put(names: seq[cstring]; files: seq[Raw]; state: cstring; done: proc(trouble: string)) =
  ## The only way onto the controller. `state` is what it should play then.
  stopSending()
  hold "Sending to the tree."
  upload(names, files, state) do (trouble: cstring; freeKB: int):
    release()
    if freeKB >= 0: roomFor(freeKB)
    done $trouble

proc playAlone(name: string; file: Bytes; done: proc(trouble: string)) =
  ## Leave a loop playing on the controller with nobody there. Any WLED 16 can:
  ## its Image effect plays a GIF from its own storage.
  put(@[cstring(name & ".gif")], @[file.raw], loopState(name)) do (trouble: string):
    done(if trouble != "": trouble
         elif imageFx < 0: "The file is on the controller, but this WLED has no Image effect to play it."
         else: "")

proc mapSay(text: string) = ($$"mapSay").textContent = cstring(text)

proc useMap(yes: bool) =
  trust = yes and measured.len == Lights
  keep("trust", if trust: cstring"yes" else: "no")
  ($$"mapped").hidden = measured.len != Lights
  ($$"model").hidden = trust
  ($$"byCamera").pressed(trust)
  ($$"bySliders").pressed(not trust)
  if wound:
    refit()

proc saveMap(): string =
  ## Four whole numbers a light, for this browser and for the controller.
  result = $int(measuredBroad * 10000)
  for spot in measured:
    for v in [ord(spot.on), int(spot.turn * 10000), int(spot.down * 10000), int(spot.radius * 10000)]:
      result.add "," & $v

proc loadMap(text: string): bool =
  let parts = text.strip.split(',')
  if parts.len != 1 + 4 * Lights: return false
  var v: seq[int]
  for p in parts:
    if p.len == 0 or p.len > 9 or not p.allCharsInSet({'0'..'9', '-'}): return false
    v.add cstring(p).num
  measuredBroad = v[0] / 10000
  measured = @[]
  for i in 0 ..< Lights:
    measured.add Spot(on: v[1 + i * 4] == 1, turn: v[2 + i * 4] / 10000,
                      down: v[3 + i * 4] / 10000, radius: v[4 + i * 4] / 10000)
  true

proc setEnds(fresh = false) =
  ## Start the sliders where the camera thinks the loose ends are. `fresh`
  ## forgets where you had put them for the last map.
  var at = 0
  for s, count in Strings:
    var a, b = 0
    while a < count and not measured[at + a].on: inc a
    while b < count - a and not measured[at + count - 1 - b].on: inc b
    for (side, n) in [("a", a), ("b", b)]:
      let id = cstring("off" & $s & side)
      ($$id).value = cstring($min(n, 200))
      if fresh: keep(id, "")
    at += count

proc placeAll(dots: seq[seq[Seen]]): string =
  ## Turn what was seen into places, and say how it went.
  let s = survey(dots, Strings)
  var
    seen = 0
    good = 0
    order: seq[(float, string)]
  for d in dots: seen = max(seen, d.len)
  let spots = s.spots
  var at = 0
  for i, t in s.strands:
    if t.ok:
      inc good
      let (a, b) = (spots[at + t.a], spots[at + t.b - 1])
      order.add ((a.down + b.down) / 2, "String " & $(i + 1) & " runs " &
        (if b.down > a.down: "down" else: "up") & ", with " & $(t.count - (t.b - t.a)) & " lights off the tree.")
    at += t.count
  if good == 0: return "Only " & $seen & " lights could be read, which isn't enough. Darker room, closer, and keep the phone still?"
  measured = spots
  measuredBroad = s.broad
  setEnds(fresh = true)
  if not wound: ($$"wound").click()
  fromAbove = false
  useMap(true)
  let whole = good == Strings.len
  if whole:                                         # or it's no better than the last one
    keep("map", cstring(saveMap()))
    if onTree:
      put(@[cstring"tree-map.txt"], @[saveMap().toBytes.raw], "") do (trouble: string):
        if trouble != "": mapSay "The map is kept on this phone, but not on the tree. " & trouble
  order.sort(proc(a, b: (float, string)): int = cmp(a[0], b[0]))
  result = "Read " & $seen & " lights. From the top: "
  for (_, text) in order: result.add text & " "
  if not whole: result.add "The rest couldn't be made out, so this map isn't kept: reload the page to have the last one back. "
  result.add "The lights fit to within " & formatFloat(s.error * 1.67, ffDecimal, 1) & " cm."

proc readFilm(f: Picked; side: int) =
  ## Watch once for the rhythm, then go back for each picture.
  if side == 1 and found[0].len == 0:
    mapSay "Do the front first."
    return
  if side == 0: found[1] = @[]
  mapSay "Watching the video. Keep this page open."
  stopSending()
  hold "Reading the lights."
  run(false)
  scan(f, proc(done: float) =
      mapSay(if done < 0: "Your phone won't start the video by itself. Tap here to start it."
             else: "Watching the video: " & $int(done * 100) & "%.")) do (
      times: seq[float]; small: seq[Bytes]; w, h: int; film: Reading):
    let found2 = rounds(times, glows(small))
    if found2.len == 0:
      film.close()
      release()
      run(true)
      mapSay(if times.len < 10: "This browser couldn't read that video: " & $film.why & "." else:
        "There's no whole round of blinking in that video. Start the pattern first, then film for 40 seconds.")
      return
    let (a, b) = found2[0]
    var
      at: seq[float]
      finder = initFinder(w, h, Lights)
    for k in 0 ..< States: at.add a + (b - a) * (k.float + 0.5) / States
    film.pictures(at, proc(k: int; grey: seq[int]) =
      finder.look(k, grey)
      mapSay "Reading the lights: " & $(100 * (k + 1) div States) & "%.") do ():
      film.close()
      mapSay "Working out where they are."
      later(proc() =
        found[side] = finder.seen(Strings)
        var all = @[found[0]]
        if found[1].len > 0: all.add found[1]
        release()
        mapSay placeAll(all)
        run(true))

for side in 0 .. 1:
  capture side:
    ($$(if side == 0: cstring"filmFront" else: "filmBack")).on("change", proc(e: Ev) =
      let f = e.target.files.first
      if not f.isNil: readFilm(f, side))
($$"blink").on("click", proc(e: Ev) =
  mapSay "Sending the pattern."
  let
    (frames, delays) = pattern(Lights, 160)
    (w, h) = sides(Lights)
  playAlone("blink", initLoop(frames, delays, w, h).gif) do (trouble: string):
    mapSay(if trouble != "": trouble
      else: "The tree is blinking. Film all of it from the front for 40 seconds, then choose the video here."))
($$"byCamera").on("click", proc(e: Ev) = useMap(true))
($$"bySliders").on("click", proc(e: Ev) = useMap(false))
const GivenMap = staticRead("trees/first/tree-map.txt")
let ownMap = loadMap($kept("map"))                 # measured in this browser
if ownMap or loadMap(GivenMap):   # or the one this page came with
  setEnds()
  useMap(kept("trust") != "no")
for s in 0 ..< Strings.len:
  for side in ["a", "b"]:
    let id = cstring("off" & $s & side)
    let was = kept(id)
    if was != "": ($$id).value = was
    capture id:
      ($$id).on("input", proc(e: Ev) = nudge())
      ($$id).on("change", proc(e: Ev) = (keep(id, ($$id).value); refit()))

proc settle(r: Route) =
  route = r
  ($$"bridge").hidden = r == Nowhere
  ($$"nobridge").hidden = r != Nowhere
  ($$"where-to").hidden = r != Bridge
if served():                                        # who gave us this page?
  probe do (version: float, arch, about: cstring, freeKB: int):
    if version < 0: settle(Bridge)
    else:
      small = arch == "esp8266"
      ($$"safe").hidden = false
      ($$"keepLoop").hidden = false
      ($$"keepBox").hidden = false
      listLoops()
      onTree = true
      ($$"blinkBox").hidden = false
      if not ownMap:                                # another phone may have measured it
        fetchBytes("/tree-map.txt") do (file: Bytes):
          var text = ""
          for b in file: text.add char(b)
          if loadMap(text):
            keep("map", cstring(text))
            setEnds()
            useMap(true)
      effects do (names: seq[cstring]):
        for i, name in names:
          if name == "Image": imageFx = i
          if name == "Dreambox": dreamFx = i
        ($$"noDream").hidden = dreamFx >= 0
        ($$"build").textContent = cstring($($$"build").textContent & ", on " & $about &
          (if dreamFx >= 0: "" else: ", no Dreambox"))
      roomFor(freeKB)
      ($$"about").textContent = about
      settle(if version >= 16: Pixels else: Text)
      if route == Text: ($$"linear").checked = false    # that way WLED corrects them
      ($$"wound").click()
($$"find").on("click", proc(e: Ev) =
  ($$"air").textContent = "Looking."
  search do (names, addresses: seq[cstring]):
    if names.len > 0: ($$"to").value = addresses[0]
    var text = if names.len == 0: "None answered. Type its address instead." else: "Found "
    for i, name in names:
      if i > 0: text.add ", "
      text.add $name & " (" & $addresses[i] & ")"
    ($$"air").textContent = cstring(text))
($$"send").on("click", proc(e: Ev) =
  sending = not sending and (route != Bridge or ($$"to").value != "")
  if not sending: handBack()
  ($$"send").pressed(sending)
  ($$"air").textContent = if sending: "Connecting." else: "Not sending.")
proc cleaned(text: cstring): string =
  ## Fit for a file name.
  for c in $text:
    if c in {'a'..'z', '0'..'9', '-'}: result.add c
    elif c in {'A'..'Z'}: result.add c.toLowerAscii

proc safeName(id: cstring): string = cleaned(($$id).value)

($$"install").on("click", proc(e: Ev) =
  let name = safeName("dream")
  if name == "" or warming or box.seen < 100:
    ($$"installed").textContent = "Give it a name, and let it watch for a while first."
    return
  makeCopy()
  ($$"installed").textContent = "Uploading."
  # Alongside a loop's own clip, if that's what it learned from.
  var
    names = @[cstring(name & ".drm")]
    files = @[copy.raw]
  if source == FromLoop:
    names.add cstring(name & ".gif")
    files.add reelFile.raw
  put(names, files, dreamState(name, dreaming())) do (trouble: string):
    let news =
      if trouble != "": trouble
      elif dreamFx < 0: name & ".drm is on the controller, but this WLED has no Dreambox effect yet."
      else: "The tree is dreaming " & name & " by itself. You can close this page."
    ($$"installed").textContent = cstring(news)
    listLoops())

proc startTape(to: Mode) =
  run(true)
  if source == FromVideo and dreaming() < 100: footage.rewind()
  clipAt = footage.time()
  tapeClock = clock()
  go to

($$"tape").on("click", proc(e: Ev) = (if recording(): cut() else: startTape(Recording)))
($$"keepOn").on("click", proc(e: Ev) =
  if source == FromVideo and not primed: return
  touched = true                                    # leave the slider where it is
  stopSending()
  startTape(Keeping)
  keepSay "Recording.")
($$"again").on("click", proc(e: Ev) =
  let playing = mode == Replaying
  goLive()
  if not playing: go Replaying)
($$"longest").on("input", proc(e: Ev) =
  ($$"longestV").textContent = cstring($($$"longest").value & " seconds"))
($$"putLoop").on("click", proc(e: Ev) =
  let name = safeName("loop")
  if name == "":
    ($$"putSay").textContent = "Give it a name first."
    return
  if loopFile.len > roomKB * 1000:
    ($$"putSay").textContent = "It's too big for the space left. Record less, or delete something at /edit."
    return
  ($$"putSay").textContent = "Uploading."
  playAlone(name, loopFile) do (trouble: string):
    ($$"putSay").textContent = cstring(if trouble != "": trouble
      else: "The tree is playing " & name & " by itself. You can close this page. To keep it after a power cut, save it as a preset in WLED.")
    listLoops())
for tight in [false, true]:
  capture tight:
    ($$(if tight: cstring"tight" else: "roomy")).on("click", proc(e: Ev) =
      squeezed = tight
      ($$"tight").pressed(squeezed)
      ($$"roomy").pressed(not squeezed)
      copySeen = 0
      ($$"size").textContent = "Dreaming from the full 9 MB."
      if squeezed and not warming: makeCopy())
($$"budget").on("input", proc(e: Ev) = ($$"budgetV").textContent = cstring($($$"budget").value & " KB"))
($$"budget").on("change", proc(e: Ev) = (if squeezed and not warming: makeCopy()))
onLeave(proc() = (if sending and not hidden(): handBack()))
onHide(proc() =
  if hidden():
    if sending: handBack()
    if recording() and realTime(): goLive("Stopped, because the page was hidden. Try again?"))
onResize(grain)

label()
layout()
choose(FromFire)
run(running)
tick()
proc shelve(name: string) =
  ## Keep the current dream, replacing any with the same name.
  makeCopy()
  let dream = Dream(name: name, file: copy, clip: if source == FromLoop: reelFile else: @[])
  var i = 0
  while i < shelf.len and shelf[i].name < name: inc i
  if i < shelf.len and shelf[i].name == name: shelf[i] = dream else: shelf.insert(dream, i)
  var names: seq[string]
  for d in shelf: names.add d.name
  ($$"soloNames").textContent = cstring(names.join(", "))
  ($$"soloDream").value = cstring($((i * 256 + 128) div shelf.len))

proc fetchClip(at: int; into: var Bytes): int =
  result = clamp(soloClip.len - at, 0, into.len)
  for i in 0 ..< result: into[i] = soloClip[at + i]

proc firmware() =
  ## One frame, by the same rules as usermods/dreambox/dreambox.cpp in the WLED
  ## fork: which dream, how fast, and how it fades from one frame to the next.
  let dream = shelf[($$"soloDream").value.num * shelf.len div 256]
  if dream.name != soloName:
    soloClip = dream.clip
    solo = Stage(file: dream.file)
    discard solo.open(seed(), dream.clip.len, fetchClip)
    soloName = dream.name
    steppedAt = clock()
    ($$"soloMix").enable(solo.hasClip)
    ($$"soloSay").textContent = cstring("Info page: Dreambox " & dream.name & ".drm, " &
      $(dream.file.len div 1000) & " KB" & (if solo.hasClip: ", with its clip" else: ""))
  let
    pace = pow(4.0, float(($$"soloSpeed").value.num - 128) / 128)
    wait = 1000 / (solo.fps.float * pace)
  var along = (clock() - steppedAt) / wait
  if along >= 1:
    solo.step(($$"soloMix").value.num, fetchClip)
    steppedAt = clock()
    along = 0
  held = newSeq[Colour](solo.lights)
  for i in 0 ..< solo.lights:
    let c = solo.colour(i, int(along * 255))
    for j in 0 .. 2: held[i][j] = c[j].float
  outC.plot(outI, held)
  broadcast held

proc jobSay(text: string) =
  ($$"jobSay").textContent = cstring(jobNews.join(" ") & " " & text)

proc clipName(f: Picked): string =
  ## Short, fit for a file, and not one that this lot has used already.
  let
    whole = $f.name
    dot = whole.rfind('.')
  var plain = cleaned(cstring(if dot > 0: whole[0 ..< dot] else: whole))
  if plain.len > 18: plain = plain[0 ..< 18]
  if plain == "": plain = "clip"
  result = plain
  var n = 1
  while jobs.anyIt(it.name == result):
    inc n
    result = plain & $n

proc enter(j: Job) =
  job = j
  jobSince = clock()

proc nextJob()

proc finishJob(news: string) =
  jobNews.add news
  jobs.delete(0)
  nextJob()

proc nextJob() =
  if jobs.len == 0:
    enter Idle
    release()
    jobSay(
      if not onTree: "Now playing them as the tree would."
      elif onStage == 0: ""
      elif dreamFx >= 0: "The tree is playing. Its slider from watching to dreaming is in WLED."
      elif imageFx >= 0: "The tree is playing."
      else: "But this WLED has no effect that can play them.")
    if shelf.len > 0 and not onTree:
      ($$"soloMix").value = "0"
      go Previewing
    return
  enter Loading
  jobTries = 0
  let name = jobs[0].name
  jobSay "Opening " & name & "."
  openClip(jobs[0].file) do (ok: bool):
    if not ok and job == Loading and jobs[0].name == name: finishJob(name & " can't be read.")

proc work() =
  ## Each file: record it once through, learn from the recording, send both.
  if job == Idle or job == Sending: return
  if hidden():                                      # nothing plays, so nothing's late
    jobSince = clock()
    return
  let name = jobs[0].name
  case job
  of Loading:
    if source == FromVideo and primed:
      enter Taping
      startTape(Recording)
    elif clock() - jobSince > 15000: finishJob(name & " wouldn't play.")
  of Taping:
    if recording(): jobSay "Shrinking " & name & ": " & $int((clock() - jobSince) / 1000) & " seconds."
    elif mode == Replaying:
      reel = loop
      reelFile = loopFile
      reelNegative = negative
      enter Learning
      choose(FromLoop)
    elif jobTries < 2:                              # the phone dropped it, or the page was hidden
      inc jobTries
      enter Loading
    else: finishJob(name & " was interrupted.")
  of Learning:
    if warming: jobSay "Learning from " & name & "."
    else:
      shelve(name)
      if not onTree:
        finishJob(name & " is ready.")
        return
      enter Sending
      jobSay "Sending " & name & "."
      var
        names = @[cstring(name & ".gif")]
        files = @[reelFile.raw]
      if dreamFx >= 0:
        names.add cstring(name & ".drm")
        files.add copy.raw
      put(names, files, if dreamFx >= 0: dreamState(name, 0) else: loopState(name)) do (trouble: string):
        listLoops()
        if trouble == "":
          inc onStage
          finishJob(name & " is on the tree.")
        else:
          jobs.setLen(1)                            # the rest would fail too
          finishJob(trouble)
  else: discard

($$"many").on("change", proc(e: Ev) =
  if job != Idle: return
  jobs = @[]
  for f in e.target.files.all: jobs.add (clipName(f), f)
  jobNews = @[]
  onStage = 0
  if jobs.len > 0:
    if not wound: ($$"wound").click()
    hold("Working through your videos.", canStop = true)
    nextJob())
($$"busyStop").on("click", proc(e: Ev) =
  jobs.setLen(1)
  if job != Sending: finishJob("Stopped."))

proc frame() =
  work()
  if mode == Previewing: return
  if mode == Replaying:
    if not hidden(): playLoop()
    return
  if running and not hidden():
    if recording() and not realTime():                       # no need to wait for it
      let began = clock()
      while recording() and clock() - began < 30:
        tick()
        record()
    else:
      tick()
      record()
  else: broadcast held                              # or WLED would give up on us
discard every(frame, 40)
discard every(proc() = (if mode == Previewing and not hidden(): firmware()), 24)    # WLED's own pace: 42 a second
($$"preview").on("click", proc(e: Ev) =
  let showing = mode == Previewing
  goLive()
  if showing: return
  if warming or box.seen < 100:
    ($$"previewSay").textContent = "Let it watch for a moment first."
    return
  ($$"previewSay").textContent = ""
  shelve(case source
    of FromFire: "fire"
    of FromSea: "sea"
    of FromVideo, FromLoop: "clip")
  ($$"soloMix").value = cstring($(dreaming() * 255 div 100))
  go Previewing)
