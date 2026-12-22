## The browser front end: buttons, video in, pixels out. The box itself is in dreambox.nim.
import std/[math, sugar]
import dreambox, dither, scenes, palette

# --- the few bits of the browser it needs ---

type
  Style {.importc.} = ref object
    opacity: cstring
  Rect {.importc.} = ref object
    left, top, width, height: float
  Bytes {.importc.} = ref object
  Image {.importc.} = ref object
    data: Bytes
  Canvas {.importc.} = ref object
    imageSmoothingEnabled: bool
  File {.importc.} = ref object
  Files {.importc.} = ref object
  El {.importc.} = ref object
    value, textContent, src: cstring
    width, height, clientWidth, readyState, videoWidth, videoHeight: int
    style: Style
    files: Files
  Ev {.importc.} = ref object
    target: El
    clientX, clientY: float
  Timer {.importc.} = ref object

proc `$$`(id: cstring): El {.importjs: "document.getElementById(#)".}
proc all(e: El, css: cstring): seq[El] {.importjs: "Array.from(#.querySelectorAll(#))".}
proc on(e: El, name: cstring, f: proc(e: Ev)) {.importjs: "#.addEventListener(#, #)".}
proc onResize(f: proc()) {.importjs: "addEventListener('resize', #)".}
proc pressed(e: El, yes: bool) {.importjs: "#.setAttribute('aria-pressed', #)".}
proc toggle(e: El, class: cstring, yes: bool) {.importjs: "#.classList.toggle(#, #)".}
proc setVar(e: El, name: cstring, v: int) {.importjs: "#.style.setProperty(#, #)".}
proc rect(e: El): Rect {.importjs: "#.getBoundingClientRect()".}
proc canvas(e: El): Canvas {.importjs: "#.getContext('2d', {willReadFrequently: true})".}
proc image(c: Canvas, w, h: int): Image {.importjs: "#.createImageData(@)".}
proc put(c: Canvas, i: Image) {.importjs: "#.putImageData(#, 0, 0)".}
proc get(c: Canvas, w, h: int): Image {.importjs: "#.getImageData(0, 0, #, #)".}
proc draw(c: Canvas, v: El, sx, sy, sw, sh: float, w, h: int) {.importjs: "#.drawImage(#, #, #, #, #, 0, 0, #, #)".}
proc `[]`(b: Bytes, i: int): int {.importjs: "#[#]".}
proc `[]=`(b: Bytes, i: int, v: float) {.importjs: "#[#] = #".}
proc first(f: Files): File {.importjs: "(#[0] || null)".}
proc url(f: File): cstring {.importjs: "URL.createObjectURL(#)".}
proc revoke(u: cstring) {.importjs: "URL.revokeObjectURL(#)".}
proc play(v: El) {.importjs: "#.play().catch(() => {})".}
proc pause(v: El) {.importjs: "#.pause()".}
proc fill(e: El, r, g, b: float) {.importjs: "#.style.background = 'rgb(' + [#, #, #].join(' ') + ')'".}
proc paintStrip(e: El, css: cstring) {.importjs: "#.style.background = #".}
proc enable(e: El, yes: bool) {.importjs: "#.disabled = !(#)".}
proc newCanvas(): El {.importjs: "document.createElement('canvas')".}
proc every(f: proc(), ms: int): Timer {.importjs: "setInterval(#, #)".}
proc stop(t: Timer) {.importjs: "clearInterval(#)".}
proc clock(): float {.importjs: "performance.now()".}
proc hidden(): bool {.importjs: "(document.hidden)".}
proc wantsStill(): bool {.importjs: "matchMedia('(prefers-reduced-motion:reduce)').matches".}
proc seed(): uint32 {.importjs: "(Date.now() % 2147483647 + 1)".}
proc num(s: cstring): int {.importjs: "(+#)".}
proc pretty(n: int): cstring {.importjs: "#.toLocaleString()".}

# --- state ---

type
  Colour = array[3, float]
  Ramp = array[7, Colour]
  Source = enum
    FromFire, FromSea, FromVideo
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

let
  (outE, srcE, panelE, mixE, say) = ($$"out", $$"src", $$"panel", $$"mix", $$"say")
  (resE, shadesE, vid) = ($$"res", $$"sh", $$"vid")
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
  clip: cstring = nil
  tint = Palette(hue: 300, turn: 130, chroma: 0.2)
  tinted = false                # a generated palette, or the video's own colours
  mixed: Inks
  lo, hi: float                 # the clip's own black and white
  box: Box
  show: Show
  ramp: Ramp
  light, level: Light
  last, live, panel, next, shown: Frame
  glow: seq[Colour]
  outC, srcC, grabC: Canvas
  outI, srcI: Image

# --- watching ---

proc fromVideo(): bool =
  if vid.readyState < 2: return false
  let
    (w, h) = (light.w, light.h)
    s = min(vid.videoWidth / w, vid.videoHeight / h)
    (sw, sh) = (w.float * s, h.float * s)
  grabC.draw(vid, (vid.videoWidth.float - sw) / 2, (vid.videoHeight.float - sh) / 2, sw, sh, w, h)
  let px = grabC.get(w, h).data
  var histogram: array[256, int]
  for i in 0 ..< w * h:
    let v = 0.3 * px[i * 4].float + 0.59 * px[i * 4 + 1].float + 0.11 * px[i * 4 + 2].float
    light.cells[i] = v
    inc histogram[min(255, int(v))]
  var (sum, l, u) = (0, -1, 255)
  for v in 0 .. 255:
    sum += histogram[v]
    if l < 0 and sum.float > 0.03 * float(w * h): l = v
    if sum.float >= 0.985 * float(w * h):
      u = v
      break
  let ease = if primed: 0.03 else: 1.0
  lo += ease * (l.float - lo)
  hi += ease * (max(l + 12, u).float - hi)
  var
    total: Ramp
    n: array[7, int]
  for i in 0 ..< w * h:
    let v = clamp((light.cells[i] - lo) / (hi - lo), 0.0, 1.0)
    light.cells[i] = v
    let k = min(6, int(v * 7))
    inc n[k]
    for j in 0 .. 2: total[k][j] += px[i * 4 + j].float
  for k in 0 .. 6:                                  # learn its colours too
    if n[k] > 0:
      for j in 0 .. 2:
        ramp[k][j] += (if primed: 0.05 else: 1.0) * (total[k][j] / n[k].float - ramp[k][j])
  true

proc watch() =
  if source == FromVideo:
    if not fromVideo(): return
  else: show.next(light, dice)
  light.dither(live, box.levels, (if where == Before: how else: Dither.None), dice)
  if primed: box.learn(last, live)
  primed = true
  swap(last, live)              # `last` is now the newest frame

# --- showing ---

func reach(s: int): float = (4 + float(s - 2) * 0.4) / 6
  ## With few shades, stop short of white so the top one still has a colour.

proc thinned(): bool = where == After and shades < box.levels

proc shadesOf(s: int): Ramp =
  for v in 0 ..< s:
    let t = reach(s) * v.float / float(s - 1)
    if tinted:
      result[v] = encode(if thinned(): mixed.rgb[v] else: tint.colour(t))
    else:
      let i = min(5, int(t * 6))
      for j in 0 .. 2: result[v][j] = ramp[i][j] + (ramp[i + 1][j] - ramp[i][j]) * (t * 6 - i.float)

proc paint(c: Canvas, img: Image, f: Frame, ease = 0.0) =
  ## `ease` fades between frames, like an LED's afterglow: 1 = no fade, 0 = off.
  var s = box.levels
  let thin = thinned()
  if thin:
    var bright: array[MaxLevels, float]
    for v in 0 ..< s:
      bright[v] = v.float / float(s - 1)
      if tinted: bright[v] = mixed.blend(tint, bright[v] * reach(shades))
    for i in 0 ..< f.cells.len: level.cells[i] = bright[f.cells[i].int]
    s = shades
    level.dither(shown, s, how, dice)
  let pal = shadesOf(s)
  let px = img.data
  for i in 0 ..< f.cells.len:
    let k = if thin: shown.cells[i].int else: f.cells[i].int
    for j in 0 .. 2:
      var v = pal[k][j]
      if ease > 0:
        glow[i][j] += ease * (v - glow[i][j])
        v = glow[i][j]
      px[i * 4 + j] = v
    px[i * 4 + 3] = 255
  c.put(img)

proc dreaming(): int = mixE.value.num

proc tell() =
  let n = $box.seen.pretty
  say.textContent = cstring(
    if source == FromVideo and not primed: "Waiting for the video."
    elif warming: "Watching. " & n & " frames so far."
    elif dreaming() == 100: "Cable out. It is running on " & n & " remembered frames."
    elif dreaming() == 0: "Showing the video as it comes in. " & n & " frames watched."
    else: "Part video, part dice. " & n & " frames watched.")
  srcE.style.opacity = if dreaming() == 100 and not warming: "0.3" else: "1"

proc glide() =
  var timer: Timer
  proc nudge() =
    if touched or warming or dreaming() >= 100: stop(timer)
    elif running: mixE.value = cstring($(dreaming() + 2))
  timer = every(nudge, 50)

proc dreamFromStatic() =
  fromStatic = false
  mixE.value = "100"
  panel.noise(dice, box.levels)

proc tick() =
  let cableOut = dreaming() == 100 and not warming
  if not cableOut:
    watch()
    if warming:
      let
        goal = max(500, 1200 * 2560 div light.cells.len)
        t = clock()
      while box.seen < goal and clock() - t < 28: watch()
      if box.seen >= goal:
        warming = false
        if fromStatic: dreamFromStatic()
        elif not touched: glide()
  if warming or dreaming() == 0 or box.seen == 0:
    for i, v in last.cells: next.cells[i] = v
  else:
    let mix = if cableOut: 0.0 else: pow(1 - dreaming() / 100, 2.5)
    box.dream(panel, next, last, mix, dice)
  swap(panel, next)
  paint(outC, outI, panel, if running: 0.55 else: 1.0)
  if not cableOut: paint(srcC, srcI, last)
  tell()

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
  if source == FromVideo:
    if dreaming() == 100 or not running: vid.pause() else: vid.play()

proc start() =                                      # forget everything, watch again
  box = newBox(if where == Before: shades else: MaxLevels)
  primed = false
  warming = source != FromVideo
  ramp = case source
    of FromFire: FireRamp
    of FromSea: SeaRamp
    of FromVideo: GreyRamp
  if source == FromVideo: mixE.value = "0"
  else:
    show = initShow(if source == FromFire: Fire else: Sea)
    for _ in 1 .. 150: show.next(light, dice)
    watch()
    for i, v in last.cells: panel.cells[i] = v
  swatches()
  cable()

proc redraw() =
  swatches()
  if not running:
    paint(outC, outI, panel, 1)
    tell()

proc dots() = panelE.toggle("bare", outE.clientWidth / outE.width < 4)

proc resize(w: int) =
  let h = w * 5 div 8
  light = initGrid[float](w, h)
  level = light
  last = initGrid[uint8](w, h)
  live = last
  panel = last
  next = last
  shown = last
  glow = newSeq[Colour](w * h)
  for e in [outE, srcE, grab]:
    e.width = w
    e.height = h
  outC = outE.canvas
  srcC = srcE.canvas
  grabC = grab.canvas
  outI = outC.image(w, h)
  srcI = srcC.image(w, h)
  panelE.setVar("--w", w)
  panelE.setVar("--h", h)
  dots()

proc run(yes: bool) =
  running = yes
  ($$"play").textContent = if yes: "Pause" else: "Play"
  cable()

proc choose(s: Source) =
  source = s
  touched = false
  fromStatic = false
  mixE.value = "0"
  ($$"fire").pressed(s == FromFire)
  ($$"sea").pressed(s == FromSea)
  ($$"fileL").toggle("on", s == FromVideo)
  if s != FromVideo: vid.pause()
  start()

proc label() =
  ($$"resV").textContent = cstring($resE.value & " × " & $(resE.value.num * 5 div 8))
  ($$"shV").textContent = shadesE.value

proc press(group: El, value: cstring) =
  for b in group.all("button"): b.pressed(b.value == value)

($$"fire").on("click", proc(e: Ev) = (choose(FromFire); run(true)))
($$"sea").on("click", proc(e: Ev) = (choose(FromSea); run(true)))
($$"play").on("click", proc(e: Ev) = run(not running))
($$"noise").on("click", proc(e: Ev) =
  touched = true
  if warming: fromStatic = true else: dreamFromStatic()
  run(true))
($$"file").on("change", proc(e: Ev) =
  let f = e.target.files.first
  if f.isNil: return
  if not clip.isNil: revoke(clip)
  clip = f.url
  vid.src = clip
  choose(FromVideo)
  run(true)
  e.target.value = "")
vid.on("error", proc(e: Ev) =
  if source == FromVideo:
    choose(FromFire)
    run(false)
    say.textContent = "This browser can't play that clip. Try an MP4.")
mixE.on("input", proc(e: Ev) = (touched = true; cable()))
panelE.on("pointerdown", proc(e: Ev) =              # throw in some light
  let
    r = outE.rect
    (cx, cy) = (int((e.clientX - r.left) / r.width * panel.w.float), int((e.clientY - r.top) / r.height * panel.h.float))
    reach = panel.w div 16
  for y in max(0, cy - reach) .. min(panel.h - 1, cy + reach):
    for x in max(0, cx - reach) .. min(panel.w - 1, cx + reach):
      if (x - cx) ^ 2 + (y - cy) ^ 2 <= reach ^ 2: panel[x, y] = uint8(box.levels - 1)
  redraw())
resE.on("input", proc(e: Ev) = label())
resE.on("change", proc(e: Ev) = (resize(resE.value.num); start(); redraw()))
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
onResize(dots)

resize(64)
choose(FromFire)
run(running)
tick()
proc frame() =
  if running and not hidden(): tick()
discard every(frame, 40)
