## The browser front end: buttons, video in, pixels out. The box itself is in dreambox.nim.
import std/[algorithm, math, strutils, sugar]
import dreambox, dither, scenes, palette, lay, tree, packets, player, seed, gif, giffile, stage,
       blink, survey, tape

# --- the few bits of the browser it needs ---

type
  Style {.importc.} = ref object
    opacity: cstring
  Rect {.importc.} = ref object
    left, top, width, height: float
  Raw {.importc.} = ref object
  Socket {.importc.} = ref object
    readyState, bufferedAmount: int
  Image {.importc.} = ref object
    data: Raw
  Canvas {.importc.} = ref object
    imageSmoothingEnabled: bool
  File {.importc.} = ref object
  Files {.importc.} = ref object
  El {.importc.} = ref object
    value, defaultValue, textContent, src: cstring
    checked, hidden: bool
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
proc close(s: Socket) {.importjs: "#.close()".}
proc onHide(f: proc()) {.importjs: "document.addEventListener('visibilitychange', #)".}
proc onLeave(f: proc()) {.importjs: "addEventListener('pagehide', #)".}
proc onResize(f: proc()) {.importjs: "addEventListener('resize', #)".}
proc click(e: El) {.importjs: "#.click()".}
proc pressed(e: El, yes: bool) {.importjs: "#.setAttribute('aria-pressed', #)".}
proc toggle(e: El, class: cstring, yes: bool) {.importjs: "#.classList.toggle(#, #)".}
proc setVar(e: El, name: cstring, v: int) {.importjs: "#.style.setProperty(#, #)".}
proc rect(e: El): Rect {.importjs: "#.getBoundingClientRect()".}
proc canvas(e: El): Canvas {.importjs: "#.getContext('2d', {willReadFrequently: true})".}
proc image(c: Canvas, w, h: int): Image {.importjs: "#.createImageData(@)".}
proc put(c: Canvas, i: Image) {.importjs: "#.putImageData(#, 0, 0)".}
proc get(c: Canvas, w, h: int): Image {.importjs: "#.getImageData(0, 0, #, #)".}
proc draw(c: Canvas, v: El, sx, sy, sw, sh: float, w, h: int) {.importjs: "#.drawImage(#, #, #, #, #, 0, 0, #, #)".}
proc `[]`(b: Raw, i: int): int {.importjs: "#[#]".}
proc `[]=`(b: Raw, i: int, v: float) {.importjs: "#[#] = #".}
proc first(f: Files): File {.importjs: "(#[0] || null)".}
proc url(f: File): cstring {.importjs: "URL.createObjectURL(#)".}
proc isGif(f: File): bool {.importjs: "(#.type === 'image/gif')".}
proc name(f: File): cstring {.importjs: "(#.name)".}
proc all(f: Files): seq[File] {.importjs: "Array.from(#)".}
proc fillWith(i: Image, b: Bytes) {.importjs: "#.data.set(#)".}
proc revoke(u: cstring) {.importjs: "URL.revokeObjectURL(#)".}
proc play(v: El) {.importjs: "((v) => v.play().then(() => {v.why = ''}, e => {v.why = e.name}))(#)".}
proc why(v: El): cstring {.importjs: "(#.why || '')".}
proc paused(v: El): bool {.importjs: "#.paused".}
proc inMemory(f: File, done: proc(url: cstring)) {.importjs: """
  ((f, done) => {
    // Phones tidy away what you picked, sometimes before it's been read. Keep a copy.
    const own = () => done(URL.createObjectURL(f));
    if (f.size > 150e6) return own();
    f.arrayBuffer().then(b => done(URL.createObjectURL(new Blob([b], {type: f.type}))), own);
  })(#, #)""".}
proc state(v: El): cstring {.importjs: """
  (v => ['ready ' + v.readyState, 'network ' + v.networkState, v.paused ? 'paused' : 'playing',
    v.videoWidth + ' x ' + v.videoHeight, v.why, v.error && 'error ' + v.error.code, window.trouble]
    .filter(x => x).join(', '))(#)""".}
proc load(v: El) {.importjs: "#.load()".}
proc controls(v: El, yes: bool) {.importjs: "#.controls = #".}
proc onTap(f: proc()) {.importjs: """
  (f => ['click', 'touchend'].forEach(e => document.addEventListener(e, f, true)))(#)""".}
proc pause(v: El) {.importjs: "#.pause()".}
proc fill(e: El, r, g, b: float) {.importjs: "#.style.background = 'rgb(' + [#, #, #].join(' ') + ')'".}
proc paintStrip(e: El, css: cstring) {.importjs: "#.style.background = #".}
proc enable(e: El, yes: bool) {.importjs: "#.disabled = !(#)".}
proc ink(c: Canvas, r, g, b: int) {.importjs: "#.fillStyle = 'rgb(' + [#, #, #].join(' ') + ')'".}
proc slab(c: Canvas, x, y, w, h: int) {.importjs: "#.fillRect(@)".}
proc dot(c: Canvas, x, y, r: float) {.importjs: "((c, x, y, r) => {c.beginPath(); c.arc(x, y, r, 0, 7); c.fill()})(#, #, #, #)".}
proc newBytes(n: int): Raw {.importjs: "new Uint8Array(#)".}
proc served(): bool {.importjs: "(location.protocol === 'http:')".}
type Message {.importc.} = ref object               # bytes or text, the socket doesn't mind
proc raw(b: Bytes): Raw {.importjs: "Uint8Array.from(#)".}
proc message(b: Raw): Message {.importjs: "(#)".}
proc message(s: cstring): Message {.importjs: "(#)".}
proc post(to: cstring, b: Raw, done: proc(trouble: cstring)) {.importjs: """
  ((to, b, done) => fetch('/lights?to=' + encodeURIComponent(to), {method: 'POST', body: b})
    .then(async r => done(r.ok ? '' : await r.text()), () => done('The bridge has stopped.')))(#, #, #)""".}
proc tellWled(json: cstring, done: proc(trouble: cstring)) {.importjs: """
  ((json, done) => fetch('/json/state', {method: 'POST', headers: {'Content-Type': 'application/json'},
      body: json, keepalive: true, signal: AbortSignal.timeout ? AbortSignal.timeout(5000) : undefined})
    .then(r => done(r.ok ? '' : 'error ' + r.status), () => done('no answer')))(#, #)""".}
proc probe(done: proc(version: float, arch, about: cstring, freeKB: int)) {.importjs: """
  (done => fetch('/json/info').then(r => r.json())
    .then(i => done(parseFloat(i.ver) || 0, i.arch || '', 'WLED ' + i.ver + (i.release ? ', ' + i.release : '') + (i.brand && i.brand !== 'WLED' ? ', ' + i.brand : '') + (i.u && i.u.Dreambox ? ', Dreambox firmware ' + String(i.u.Dreambox[0]).split(':')[0] : ''), i.fs ? i.fs.t - i.fs.u : 0), () => done(-1, '', '', 0)))(#)""".}
proc open(heard: proc()): Socket {.importjs: """
  (heard => {const s = new WebSocket('ws://' + location.host + '/ws'); s.onmessage = e => {if (e.data === 'pong') heard()}; return s})(#)""".}
proc send(s: Socket, m: Message) {.importjs: "#.send(#)".}
proc send(s: Socket, b: cstring) {.importjs: "#.send(#)".}
proc upload(names: seq[cstring], files: seq[Raw], state: cstring, done: proc(trouble: cstring)) {.importjs: """
  (async (names, files, state, done) => {
    const rest = ms => new Promise(r => setTimeout(r, ms));
    const tell = s => fetch('/json/state', {method: 'POST', headers: {'Content-Type': 'application/json'}, body: s});
    try {
      if (state) {await tell('{"seg":{"id":0,"fx":0}}'); await rest(1500)}      // let go of any old file first
      for (const [i, file] of files.entries()) {
        const form = new FormData();
        form.append('data', new Blob([file]), names[i]);
        const sent = await fetch('/upload', {method: 'POST', body: form});
        if (!sent.ok) return done('WLED refused ' + names[i] + ': ' + await sent.text());
        const list = await fetch('/edit?func=list', {cache: 'no-store'}).then(r => r.json()).catch(() => []);
        const there = list.find(f => f.name.replace('/', '') === names[i]);
        if (there && there.size !== file.length) return done('Only part of ' + names[i] + ' arrived. The controller may be full: delete something at /edit.');
      }
      await rest(500);
      if (state) await tell(state);
      done('');
    } catch (e) { done('That did not get through: ' + e.message); }
  })(#, #, #, #)""".}
proc effects(done: proc(names: seq[cstring])) {.importjs: """
  (done => fetch('/json/effects').then(r => r.json()).then(l => done(l.map(e => e.split(String.fromCharCode(64))[0])), () => done([])))(#)""".}
type Film {.importc.} = ref object
proc later(f: proc()) {.importjs: "setTimeout(#, 30)".}
proc close(f: Film) {.importjs: "#.close()".}
proc why(f: Film): cstring {.importjs: "(#.why || '')".}
proc scan(f: File, progress: proc(done: float),
          done: proc(times: seq[float], small: seq[Bytes], w, h: int, film: Film)) {.importjs: """
  (async (file, progress, done) => {
    // Plays a video through at double speed, keeping tiny copies of its frames.
    const v = document.createElement('video'), 
      url = URL.createObjectURL(file.size > 150e6 ? file : new Blob([await file.arrayBuffer()], {type: file.type}));
    v.muted = true; v.playsInline = true; v.setAttribute('muted', ''); v.setAttribute('playsinline', ''); v.preload = 'auto'; v.src = url;
    v.className = 'reading'; v.controls = true;      // where it can be seen, and started by hand
    document.getElementById('panel').append(v);
    const film = {v, close() {v.pause(); v.remove(); URL.revokeObjectURL(url)}};
    const times = [], small = [];
    const until = (name, ms) => new Promise((yes, no) => {
      v.addEventListener(name, yes, {once: true}); v.addEventListener('error', () => no(v.error || new Error('error')), {once: true}); setTimeout(() => no(new Error('it never loaded')), ms)});
    try {
      // An iPhone loads nothing but the size until it's told to play.
      if (v.readyState < 1) await until('loadedmetadata', 20000);
      if (!v.videoWidth) throw new Error('no picture in it');
      const long = Math.max(v.videoWidth, v.videoHeight), most = Math.min(1, 1280 / long);
      film.w = Math.round(v.videoWidth * most); film.h = Math.round(v.videoHeight * most);
      const s = 640 / long, w = Math.round(v.videoWidth * s), h = Math.round(v.videoHeight * s), B = 8;
      const c = document.createElement('canvas'); c.width = w; c.height = h;
      const g = c.getContext('2d', {willReadFrequently: true}); g.imageSmoothingQuality = 'high';
      const tw = Math.floor(w / B), th = Math.floor(h / B);
      const take = t => {
        if (times.length && t <= times[times.length - 1]) return;
        g.drawImage(v, 0, 0, w, h);
        const d = g.getImageData(0, 0, w, h).data, sum = new Uint32Array(tw * th);
        for (let y = 0; y < th * B; y++) for (let x = 0; x < tw * B; x++) {
          const i = (y * w + x) * 4; sum[(y / B | 0) * tw + (x / B | 0)] += d[i] + d[i + 1] + d[i + 2]}
        times.push(t); small.push(Array.from(sum, a => a / (3 * B * B) | 0));
        progress(Math.min(1, t / v.duration));
      };
      const start = () => Promise.race([v.play(), new Promise((_, no) => setTimeout(() => no(new Error('it would not play')), 15000))]);
      try { await start(); } catch (e) {
        if (e.name !== 'NotAllowedError') throw e;
        progress(-1);                               // it wants to be asked by hand
        await new Promise((yes, no) => {
          const tap = () => start().then(() => {document.removeEventListener('click', tap, true); yes()}, no);
          document.addEventListener('click', tap, true)});
      }
      v.playbackRate = 2;
      await new Promise(end => {
        let over = false; const stop = () => {over = true; end()};
        v.addEventListener('ended', stop, {once: true});
        const next = v.requestVideoFrameCallback
          ? () => v.requestVideoFrameCallback((_, m) => {if (over) return; take(m.mediaTime); if (times[times.length - 1] > 90) stop(); else next()})
          : () => requestAnimationFrame(() => {if (over) return; take(v.currentTime); next()});
        next();
      });
      v.pause();
    } catch (e) { film.why = (e && (e.message || e.name || 'code ' + e.code)) || 'unknown'; times.length = 0; }
    done(times, small, film.w || 0, film.h || 0, film);
  })(#, #, #)""".}
proc pictures(f: Film, at: seq[float], each: proc(k: int, grey: seq[int]), done: proc()) {.importjs: """
  (async (film, at, each, done) => {
    // The video's picture at each of these times, in grey.
    const {v, w, h} = film, c = document.createElement('canvas'); c.width = w; c.height = h;
    const g = c.getContext('2d', {willReadFrequently: true});
    for (let k = 0; k < at.length; k++) {
      await new Promise(yes => {
        let got = 0; const ok = () => {if (++got === 2) yes()};
        v.addEventListener('seeked', () => {ok(); setTimeout(ok, 120)}, {once: true});
        if (v.requestVideoFrameCallback) v.requestVideoFrameCallback(ok);
        setTimeout(yes, 3000); v.currentTime = at[k]});
      g.drawImage(v, 0, 0, w, h);
      const d = g.getImageData(0, 0, w, h).data, grey = new Array(w * h);
      for (let i = 0; i < grey.length; i++) grey[i] = (d[i * 4] + 2 * d[i * 4 + 1] + d[i * 4 + 2]) >> 2;
      each(k, grey);
    }
    done();
  })(#, #, #, #)""".}
proc toBytes(s: string): Bytes =
  for c in s: result.add uint8(c)
proc loops(done: proc(names: seq[cstring])) {.importjs: """
  (done => fetch('/edit?func=list', {cache: 'no-store'}).then(r => r.json())
    .then(l => done(l.map(f => f.name.replace('/', '')).filter(n => n.endsWith('.gif') && n !== 'blink.gif').sort()), () => {}))(#)""".}
proc fetchBytes(path: cstring, done: proc(b: Bytes)) {.importjs: """
  ((path, done) => fetch(path, {cache: 'no-store'}).then(r => r.ok ? r.arrayBuffer() : new ArrayBuffer(0))
    .then(b => done(Array.from(new Uint8Array(b))), () => done([])))(#, #)""".}
proc empty(e: El) {.importjs: "#.replaceChildren()".}
proc addButton(e: El, value, text: cstring, f: proc(e: Ev)) {.importjs: """
  ((e, value, text, f) => {const b = document.createElement('button'); b.value = value; b.textContent = text;
    b.setAttribute('aria-pressed', 'false'); b.addEventListener('click', f); e.append(b)})(@)""".}
proc search(done: proc(names, addresses: seq[cstring])) {.importjs: """
  (done => fetch('/wleds').then(r => r.json())
    .then(l => done(l.map(w => w.name), l.map(w => w.address)), () => done([], [])))(#)""".}
proc keep(id, value: cstring) {.importjs: "((k, v) => {try {localStorage.setItem('dreambox-' + k, v)} catch {}})(#, #)".}
proc kept(id: cstring): cstring {.importjs: "((k) => {try {return localStorage.getItem('dreambox-' + k) || ''} catch {return ''}})(#)".}
proc newCanvas(): El {.importjs: "document.createElement('canvas')".}
proc every(f: proc(), ms: int): Timer {.importjs: "setInterval(#, #)".}
proc stop(t: Timer) {.importjs: "clearInterval(#)".}
proc rewind(v: El) {.importjs: "#.currentTime = 0".}
proc time(v: El): float {.importjs: "#.currentTime".}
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

type Dot = object                 # a light as drawn
  x, y: float
  front, on: bool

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
  squeezed = false              # dream from a small copy, as the controller would
  copy: Bytes                   # a dream file, as the controller would have it
  copyPlayer: Player
  shelf: seq[Dream]             # dream files, as they'd be on the controller
  previewing = false            # behaving as the firmware does, with no phone
  solo: Stage
  soloClip: Bytes
  soloName = ""
  steppedAt = 0.0
  taping, replaying = false     # recording a loop, or playing it back
  spool: Tape                    # three bytes a light, in string order
  tapeClock = 0.0               # its time, in ms: often faster than ours
  keeping = false               # what's being recorded goes straight to the tree
  film: GifFile                 # a GIF being watched, as browsers won't
  filmE = newCanvas()
  filmC: Canvas
  filmDue = 0.0                 # when its next frame should show
  clipSince = 0.0               # when it was opened
  opening = false               # it hasn't reached the player yet
  filmRounds = 0                # times it has come to its end
  job = Idle                    # preparing videos for the tree by itself
  jobs: seq[File]
  jobSince = 0.0
  jobNews: seq[string]
  imageFx, dreamFx = -1         # the controller's effects that can play these
  onTree = false                # is there a controller?
  clipAt = 0.0                  # how far through the clip, in seconds
  loop: Loop
  loopFile: Bytes
  reelFile: Bytes
  reel: Loop                    # a loop opened again, as something to watch
  reelOrder: seq[int]           # which frame to show at each tick
  reelAt = 0
  reelLight: array[LoopInks, float] # how bright each of its colours counts as
  roomKB = 400                  # the biggest file to make
  copySeen = 0                  # how much the box knew when it was made
  show: Show
  ramp: Ramp
  wound = false                 # lights round a tree, or a flat panel
  clump = 1                     # neighbouring lights that act as one pixel
  measured: seq[Spot]           # where the camera found the lights
  measuredBroad = 0.0
  trust = false                 # go by that, rather than by the sliders
  found: array[2, seq[Seen]]    # what it saw, from the front and from behind
  fir: Lay                     # the lights, whichever way we know where they are
  mapping = Mapping(above: true, zoom: 1)
  spin = 0.0                    # turns a minute
  fromAbove = true              # which way the preview looks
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
  waiting = false               # for WLED to answer
  leaving = false               # hand the lights back once it has
  failures = 0                  # in a row
  sentAt, countedAt = 0.0
  sent = 0                      # frames since `countedAt`
  sending, busy = false         # broadcasting, and a frame still on its way
  last, live, view, next, shown: Frame
  glow: seq[Colour]
  outC, srcC, grabC: Canvas
  outI, srcI: Image

# --- watching ---

proc dreaming(): int = mixE.value.num

proc playing(): bool =
  ## Showing a clip as it is: no box, no palette.
  source in {FromVideo, FromLoop} and faithful and not tinted and dreaming() == 0

proc openFilm(file: Bytes): bool =
  film = readGif(file)
  if film.w == 0 or not film.next: return false
  filmE.width = film.w
  filmE.height = film.h
  filmC = filmE.canvas
  filmDue = clock() + film.delay.float * 10
  filmRounds = 0
  true

proc runFilm() =
  ## Move on to the frame that should be showing now.
  let now = clock()
  if now - filmDue > 1000: filmDue = now            # it was paused
  while filmDue <= now:
    if not film.next:
      film.rewind
      inc filmRounds
      if not film.next: return
    filmDue += film.delay.float * 10
  let img = filmC.image(film.w, film.h)
  img.fillWith(film.shades)
  filmC.put(img)

proc isFilm(): bool = film.w > 0

proc clipSize(): (int, int) =
  if isFilm(): (film.w, film.h) else: (vid.videoWidth, vid.videoHeight)

proc rewindClip() =
  if isFilm():
    film.rewind
    discard film.next
    filmDue = clock() + film.delay.float * 10
  else: vid.rewind()

proc clipTime(): float =
  ## Only good for seeing when it starts again.
  if isFilm(): -filmRounds.float else: vid.time

proc fromVideo(): bool =
  if opening: return false
  if isFilm(): runFilm()
  elif vid.readyState < 2: return false
  let
    (w, h) = (picture.w, picture.h)
    (cw, ch) = clipSize()
    s = min(cw / w, ch / h)
    (sw, sh) = (w.float * s, h.float * s)
  grabC.draw((if isFilm(): filmE else: vid), (cw.float - sw) / 2, (ch.float - sh) / 2, sw, sh, w, h)
  let px = grabC.get(w, h).data
  var histogram: array[256, int]
  for i in 0 ..< w * h:
    let v = 0.3 * px[i * 4].float + 0.59 * px[i * 4 + 1].float + 0.11 * px[i * 4 + 2].float
    picture.cells[i] = v
    for j in 0 .. 2:
      let c = px[i * 4 + j].float
      colours[j].cells[i] = if negative: 255 - c else: c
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
    if negative: v = 1 - v
    let k = min(6, int(v * 7))
    n[k] += count[i].float
    for j in 0 .. 2:
      let c = reel.palette[i][j].float
      total[k][j] += count[i].float * (if negative: 255 - c else: c)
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
      real[cell][j] += (if negative: 255 - c else: c)
  for i, n in share:
    light[i] /= n.float
    for c in real[i].mitems: c /= n.float

proc watch() =
  if source == FromVideo:
    if not fromVideo(): return
  elif source == FromLoop: fromLoop()
  else: show.next(picture, dice)
  if source == FromLoop: discard
  elif wound: (mapping.spun += spin / 60 * 0.04; fir.cover(picture, mapping, light))
  else: light = picture.cells
  if playing() and source != FromLoop:
    var channel = light
    for j in 0 .. 2:
      if wound: fir.cover(colours[j], mapping, channel) else: channel = colours[j].cells
      for i, v in channel: real[i][j] = v
  light.dither(live, box.levels, (if where == Before: how else: Dither.None), shape, debt, dice)
  if primed: box.learn(last, live)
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
  for cell in fir.cellOf: result.add(if cell == Off: [0.0, 0, 0] else: lit[cell])

proc plot(c: Canvas, img: Image, lit: seq[Colour]) =
  if not wound:
    for i, colour in lit:
      for j in 0 .. 2: img.data[i * 4 + j] = colour[j]
      img.data[i * 4 + 3] = 255
    c.put(img)
    return
  c.ink(0, 0, 0)
  c.slab(0, 0, ViewW, ViewH)
  for front in [false, true]:                       # far side first, and fainter
    let seen = if front: 1.0 else: 0.3
    for i, s in dots:
      if s.front == front and s.on:
        c.ink(int(lit[i][0] * seen), int(lit[i][1] * seen), int(lit[i][2] * seen))
        c.dot(s.x, s.y, if fromAbove: 3.0 elif front: 3.6 else: 2.4)

proc paint(c: Canvas, img: Image, f: Frame, ease = 0.0): seq[Colour] {.discardable.} =
  ## `ease` fades between frames, like an LED's afterglow: 1 = no fade, 0 = off.
  let thin = thinned()
  if thin:
    let bright = brightness()
    for i, v in f: level[i] = bright[v]
    level.dither(shown, shades, how, shape, debt, dice)
  let pal = shadesOf(if thin: shades else: box.levels)
  var lit = newSeq[Colour](f.len)
  for i in 0 ..< f.len:
    lit[i] = if playing(): real[i] else: pal[if thin: shown[i] else: f[i]]
    if ease > 0:
      for j in 0 .. 2: glow[i][j] += ease * (lit[i][j] - glow[i][j])
      lit[i] = glow[i]
  lit = if lining > 0 and wound and ease > 0: guide() else: lit.spread
  c.plot(img, lit)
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

proc sendNext() =
  ## One piece at a time, each with a ping behind it. WLED's pong brings the
  ## next. Two pieces at once can share a network packet, and WLED drops those;
  ## its other replies can be a second late, so they're no use for pacing.
  if queue.len == 0: return
  link.send(queue[0])
  link.send(cstring(ping))
  queue.delete(0)
  sentAt = clock()

proc handBack() =
  ## Let WLED go back to its own effects, and let go of the connection. A
  ## phone puts hidden pages to sleep, and a controller still talking to a
  ## sleeping page runs out of memory.
  queue = @[]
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
  sentAt = clock()
  if leaving:
    handBack()
    return
  inc sent
  let since = clock() - countedAt
  if since > 1000 and sending:
    let rate = $int(1000 * sent.float / since + 0.5) & " frames a second"
    air "Sending " & $held.len & " lights, " & rate &
        (if route == Text: ". WLED 16 would be faster." else: ".")
    sent = 0
    countedAt = clock()

proc answered() =
  if not sending: queue = @[]
  if queue.len > 0: sendNext() else: landed()

proc toOld(lit: seq[Colour]) =
  # Late frames are dropped, not queued. A short rest after each one leaves the
  # controller time for everything else, and trouble means a much longer rest.
  let rest = if failures > 0: 3000.0 else: 40.0
  if waiting or clock() - sentAt < rest: return
  waiting = true
  tellWled(cstring(json(lit.bytes))) do (trouble: cstring):
    if trouble == "": landed()
    else:
      waiting = false
      leaving = false
      sentAt = clock()
      inc failures
      if failures >= 5:
        sending = false
        ($$"send").pressed(false)
        air "Stopped: WLED isn't answering (" & $trouble & "). Give it a minute, or restart it."
      elif sending: air "No luck (" & $trouble & "). Trying again shortly."

proc toHost(lit: seq[Colour]) =
  let since = clock() - sentAt
  if link.isNil or link.readyState > 1:
    if since > 2000:
      sentAt = clock()
      air(if link.isNil: "Connecting." else: "Lost the lights. Trying again.")
      queue = @[]
      waiting = false
      link = open(answered)
    return
  # Still sending the last frame? Then skip this one, unless WLED has gone quiet.
  if link.readyState != 1 or (waiting and since < 1500): return
  waiting = true
  queue = @[]
  for packet in ddp(lit.bytes, small): queue.add packet.raw.message
  sendNext()

proc realTime(): bool =
  ## Watching something that takes as long as it takes. All else can hurry.
  source == FromVideo and dreaming() < 100

proc broadcast(lit: seq[Colour]) =
  if not sending or hidden() or (taping and not realTime()): return
  case route
  of Nowhere: discard
  of Bridge: toBridge(lit)
  of Pixels: toHost(lit)
  of Text: toOld(lit)

proc tell() =
  let n = $box.seen.pretty
  say.textContent = cstring(
    if source == FromVideo and not primed:
      if clock() - clipSince < 3000: "Opening the video."
      else: "Your phone hasn't started the video. Press play on it above. (" & $vid.state & ")"
    elif warming: "Watching. " & n & " frames so far."
    elif dreaming() == 100: "Cable out. It is running on " & n & " remembered frames."
    elif dreaming() == 0: "Showing the video as it comes in. " & n & " frames watched."
    else: "Part video, part dice. " & n & " frames watched.")
  let stuck = source == FromVideo and not primed and not isFilm() and clock() - clipSince > 3000
  panelE.toggle("ask", stuck)                       # bring the real player to the front
  vid.controls(stuck)
  srcE.style.opacity = if dreaming() == 100 and not warming: "0.3" else: "1"

proc glide() =
  var timer: Timer
  let since = source
  proc nudge() =
    if source != since or touched or warming or dreaming() >= 100: stop(timer)
    elif running: mixE.value = cstring($(dreaming() + 2))
  timer = every(nudge, 50)

proc preview(yes: bool)
proc stopTape()

proc makeCopy() =
  ## Pack the dream into a file, colours and all, and play it from there.
  var look = Look(fps: 25)
  if wound: look.cellOf = fir.cellOf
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

proc tick() =
  let cableOut = dreaming() == 100 and not warming
  if not cableOut:
    watch()
    if warming:
      let
        goal = clamp(1200 * 2560 div shape.len, 500, 2000)
        t = clock()
      while box.seen < goal and clock() - t < 28: watch()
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
  held = paint(outC, outI, view, if running: 0.55 else: 1.0)
  broadcast held
  if not cableOut: paint(srcC, srcI, last)
  tell()

# --- recording a loop ---

proc tapeSay(text: string) = ($$"tapeSay").textContent = cstring(text)

proc replay(yes: bool) =
  replaying = yes
  ($$"again").pressed(yes)

proc keepSay(text: string) = ($$"keepSay").textContent = cstring(text)
proc playAlone(name: string; file: Bytes; done: proc(trouble: string))

proc cut() =
  ## Stop recording, and make the file.
  let once = realTime()                                 # a clip has its own ending
  taping = false
  ($$"tape").textContent = "Record"
  let (w, h) = if wound: sides(Lights) else: (picture.w, picture.h)
  let kept = spool.keep(w, h, room = roomKB * 1000, seam = if once: 0 else: 25, shorten = keeping)
  spool = Tape()
  if kept.file.len == 0: return
  loop = kept.loop
  loopFile = kept.file
  ($$"taped").hidden = false
  let about = formatFloat(kept.seconds, ffDecimal, 1) & " seconds, " & $loop.frames.len & " frames, " &
    $((loopFile.len + 999) div 1000) & " KB"
  let big = loopFile.len > roomKB * 1000
  tapeSay about & (if big: ". That's too big for the controller: record less." else: ".")
  replay true
  steppedAt = clock()
  if keeping:
    keeping = false
    ($$"keepOn").enable(true)
    if big: keepSay "It's too big for the space left. Delete something at /edit."
    else:
      keepSay "Sending it."
      playAlone("kept", loopFile) do (trouble: string):
        keepSay(if trouble != "": trouble else: "The tree is going by itself now, round and round: " & about &
          ". You can close this page. Its sliders do nothing until you press this again, or Broadcast.")

proc stopTape() =
  ## The page is starting over.
  if taping:
    taping = false
    ($$"tape").textContent = "Record"
    tapeSay ""
    if keeping:
      keeping = false
      ($$"keepOn").enable(true)
      keepSay "Stopped."
  if replaying: replay false

proc record() =
  ## Called after every frame that's drawn.
  if not taping or warming: return
  let
    longest = if job == Taping or (keeping and realTime()): 60.0 elif keeping: 40.0 else: ($$"longest").value.num.float
    looped = source == FromVideo and clipTime() < clipAt
  clipAt = clipTime()
  if realTime(): tapeClock = clock()
  else: tapeClock += 40
  if not looped: spool.add(held.bytes(linear = false), tapeClock)
  if looped or spool.seconds > longest: cut()
  else:
    let said = "Recording: " & $int(spool.seconds) & " seconds."
    if keeping: keepSay said else: tapeSay said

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
  if source == FromVideo:
    if dreaming() == 100 or not running or isFilm(): vid.pause() else: vid.play()

proc start() =                                      # forget everything, watch again
  if previewing: preview(false)
  stopTape()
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
  if previewing: preview(false)
  if replaying:
    replay false
    tapeSay "Back to the live picture, to show the change. Record again to keep it."
  swatches()
  if not running:
    held = paint(outC, outI, view, 1)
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
  mapping.zoom = ($$"zoom").value.num / 100
  mapping.right = ($$"right").value.num / 100
  mapping.down = ($$"down").value.num / 100
  mapping.open = ($$"open").value.num / 100
  spin = ($$"spin").value.num / 2
  if spin == 0: mapping.spun = 0
  for id in [cstring"zoom", "right", "down", "open"]:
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
    w = if wound: 64 else: resE.value.num
    h = w * 5 div 8
  let (cw, ch) = clipSize()
  if wound and source == FromVideo and cw > 0:      # keep all of a clip
    w = max(8, 96 * cw div max(cw, ch))
    h = max(8, 96 * ch div max(cw, ch))
  picture = initPicture(w, h)
  for c in colours.mitems: c = picture
  if wound:
    measure()
    shape = fir.shape
  else: shape = panel(w, h)
  light = newSeq[float](shape.len)
  level = light
  last = newSeq[uint8](shape.len)
  live = last
  view = last
  next = last
  shown = last
  debt = @[]
  shelf = @[]                                       # made for the old shape
  ($$"taped").hidden = true
  glow = newSeq[Colour](shape.len)
  real = glow
  grab.width = w
  grab.height = h
  for e in [outE, srcE]:
    e.width = if wound: ViewW else: w
    e.height = if wound: ViewH else: h
  outC = outE.canvas
  srcC = srcE.canvas
  grabC = grab.canvas
  outI = outC.image(outE.width, outE.height)
  srcI = srcC.image(outE.width, outE.height)
  panelE.setVar("--w", w)
  panelE.setVar("--h", h)
  ($$"resBox").hidden = wound
  ($$"clumpBox").hidden = not wound
  grain()

proc run(yes: bool) =
  stopTape()
  running = yes
  ($$"play").textContent = if yes: "Pause" else: "Play"
  cable()

proc press(group: El, value: cstring) =
  for b in group.all("button"): b.pressed(b.value == value)

proc choose(s: Source) =
  source = s
  touched = s == FromLoop                           # leave the slider alone
  fromStatic = false
  mixE.value = "0"
  ($$"fire").pressed(s == FromFire)
  ($$"sea").pressed(s == FromSea)
  ($$"fileL").toggle("on", s == FromVideo)
  ($$"clip").hidden = s notin {FromVideo, FromLoop}
  if s != FromLoop: ($$"saved").press("")
  if s != FromVideo: vid.pause()
  start()

proc label() =
  ($$"resV").textContent = cstring(
    $resE.value & " × " & $(resE.value.num * 5 div 8))
  let size = Clumps[($$"clump").value.num]
  ($$"clumpV").textContent = cstring($(Lights div size) & " pixels" &
    (if size > 1: ", " & $size & " lights each" else: ""))
  ($$"shV").textContent = shadesE.value

($$"fire").on("click", proc(e: Ev) = (choose(FromFire); run(true)))
($$"sea").on("click", proc(e: Ev) = (choose(FromSea); run(true)))
($$"play").on("click", proc(e: Ev) = run(not running))
($$"noise").on("click", proc(e: Ev) =
  touched = true
  if warming: fromStatic = true else: dreamFromStatic()
  run(true))
proc openClip(f: File; done: proc(ok: bool)) =
  ## Watch a video or a GIF. `done` once we know if it can be.
  film = GifFile()
  if not clip.isNil: revoke(clip)
  clipSince = clock()
  opening = true
  primed = false
  if f.isGif:
    clip = f.url
    fetchBytes(clip) do (file: Bytes):
      opening = false
      let ok = openFilm(file)
      if ok:
        if wound: layout()
        choose(FromVideo)
        run(true)
      done(ok)
  else:
    f.inMemory do (url: cstring):
      opening = false
      clipSince = clock()
      clip = url
      vid.src = clip
      choose(FromVideo)
      run(true)
      done(true)

for id in [cstring"file", "many", "filmFront", "filmBack"]:
  ($$id).on("click", proc(e: Ev) =
    e.target.value = ""                             # so the same one can be picked again
    # A phone that won't let a page start a video by itself will, once it has
    # been touched while a finger is down.
    if source != FromVideo: vid.load())
($$"file").on("change", proc(e: Ev) =
  let f = e.target.files.first
  if f.isNil: return
  openClip(f) do (ok: bool):
    if not ok: say.textContent = "That GIF can't be read.")
vid.on("loadedmetadata", proc(e: Ev) = (if source == FromVideo and wound and not isFilm(): (layout(); start())))
($$"faithful").on("click", proc(e: Ev) =
  faithful = not faithful
  ($$"faithful").pressed(faithful))
($$"negative").on("click", proc(e: Ev) =
  negative = not negative
  ($$"negative").pressed(negative)
  start())
onTap(proc() =                                      # a phone may insist on being asked by hand
  if source == FromVideo and running and dreaming() < 100 and not isFilm() and vid.paused and
      (primed or clock() - clipSince < 3000): vid.play())      # after that it has a play button
vid.on("error", proc(e: Ev) =
  if source == FromVideo and not isFilm():
    choose(FromFire)
    run(false)
    say.textContent = "This browser can't play that clip. Try an MP4.")
mixE.on("input", proc(e: Ev) =
  touched = true
  if replaying: replay false
  cable())
panelE.on("pointerdown", proc(e: Ev) =              # throw in some light
  let
    r = outE.rect
    x = (e.clientX - r.left) / r.width * outE.width.float
    y = (e.clientY - r.top) / r.height * outE.height.float
    near = outE.width / 16
  for i in 0 ..< shape.len:
    if not wound and hypot(shape.x[i].float - x, shape.y[i].float - y) <= near:
      view[i] = uint8(box.levels - 1)
  if wound:
    for i, dot in dots:
      if dot.on and dot.front and hypot(dot.x - x, dot.y - y) <= near and fir.cellOf[i] != Off:
        view[fir.cellOf[i]] = uint8(box.levels - 1)
  redraw())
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
const Tweaks = [cstring"turns", "taper", "twist", "zoom", "right", "down", "open", "spin"]
for id in Tweaks:
  let saved = kept(id)
  if saved != "": ($$id).value = saved
  capture id:
    ($$id).on("input", proc(e: Ev) = (measure(); redraw()))
    ($$id).on("change", proc(e: Ev) = (keep(id, ($$id).value); layout(); start(); redraw()))
if kept("round") == "yes": mapping.above = false
if kept("base") == "no": ($$"base").checked = false
($$"base").on("change", proc(e: Ev) =
  keep("base", if ($$"base").checked: cstring"yes" else: "no")
  layout()
  start()
  redraw())
($$"reset").on("click", proc(e: Ev) =
  for id in Tweaks:
    ($$id).value = ($$id).defaultValue
    keep(id, "")
  layout()
  start()
  redraw())
for above in [false, true]:
  capture above:
    ($$(if above: cstring"over" else: "round")).on("click", proc(e: Ev) =
      mapping.above = above
      fromAbove = above
      keep("round", if above: cstring"no" else: "yes")
      layout()
      start()
      redraw())
    ($$(if above: cstring"top" else: "side")).on("click", proc(e: Ev) =
      fromAbove = above
      measure()
      redraw())
fromAbove = mapping.above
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

proc playState(fx: int; name: string; dreaming: int): cstring =
  if fx < 0: ""                                     # nothing there to play it
  else: cstring("{\"on\":true,\"seg\":{\"id\":0,\"frz\":false,\"grp\":1,\"fx\":" & $fx &
    ",\"sx\":128,\"ix\":0,\"c1\":" & $(dreaming * 255 div 100) & ",\"n\":\"" & name & "\"}}")
proc loopState(name: string): cstring = playState(imageFx, name & ".gif", 0)
proc dreamState(name: string; dreaming: int): cstring = playState(dreamFx, name, dreaming)

proc playAlone(name: string; file: Bytes; done: proc(trouble: string)) =
  ## Leave a loop playing on the controller with nobody there. Any WLED 16 can:
  ## its Image effect plays a GIF from its own storage.
  upload(@[cstring(name & ".gif")], @[file.raw], loopState(name)) do (trouble: cstring):
    done(if trouble != "": $trouble
         elif imageFx < 0: "The file is on the controller, but this WLED has no Image effect to play it."
         else: "")

proc stopSending() =
  ## The tree can't take our frames and play by itself too.
  if sending:
    sending = false
    handBack()
    ($$"send").pressed(false)
    air "Not sending."

proc mapSay(text: string) = ($$"mapSay").textContent = cstring(text)

proc useMap(yes: bool) =
  trust = yes and measured.len == Lights
  keep("trust", if trust: cstring"yes" else: "no")
  ($$"mapped").hidden = measured.len != Lights
  ($$"model").hidden = trust
  ($$"byCamera").pressed(trust)
  ($$"bySliders").pressed(not trust)
  if wound:
    layout()
    start()
    redraw()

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
  keep("map", cstring(saveMap()))
  setEnds(fresh = true)
  if not wound: ($$"wound").click()
  fromAbove = false
  useMap(true)
  if onTree: upload(@[cstring"tree-map.txt"], @[saveMap().toBytes.raw], "", proc(trouble: cstring) = discard)
  order.sort(proc(a, b: (float, string)): int = cmp(a[0], b[0]))
  result = "Read " & $seen & " lights. From the top: "
  for (_, text) in order: result.add text & " "
  if good < Strings.len: result.add "The rest couldn't be made out. "
  result.add "The lights fit to within " & formatFloat(s.error * 1.67, ffDecimal, 1) & " cm."

proc readFilm(f: File; side: int) =
  ## Watch once for the rhythm, then go back for each picture.
  mapSay "Watching the video. Keep this page open."
  stopSending()
  run(false)
  scan(f, proc(done: float) =
      mapSay(if done < 0: "Your phone won't start the video by itself. Tap here to start it."
             else: "Watching the video: " & $int(done * 100) & "%.")) do (
      times: seq[float]; small: seq[Bytes]; w, h: int; film: Film):
    let found2 = rounds(times, glows(small))
    if found2.len == 0:
      film.close()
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
        if side == 1 and found[0].len == 0:
          mapSay "Do the front first."
          return
        var all = @[found[0]]
        if found[1].len > 0: all.add found[1]
        mapSay placeAll(all)
        run(true))

for side in 0 .. 1:
  capture side:
    ($$(if side == 0: cstring"filmFront" else: "filmBack")).on("change", proc(e: Ev) =
      let f = e.target.files.first
      if not f.isNil:
        if side == 0: found[1] = @[]
        readFilm(f, side))
($$"blink").on("click", proc(e: Ev) =
  mapSay "Sending the pattern."
  stopSending()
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
      ($$id).on("input", proc(e: Ev) = (measure(); redraw()))
      ($$id).on("change", proc(e: Ev) = (keep(id, ($$id).value); layout(); start(); redraw()))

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
      roomKB = clamp(freeKB - 100, 0, 400)          # and leave room for its settings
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
  stopSending()
  ($$"installed").textContent = "Uploading."
  # Alongside a loop's own clip, if that's what it learned from.
  var
    names = @[cstring(name & ".drm")]
    files = @[copy.raw]
  if source == FromLoop:
    names.add cstring(name & ".gif")
    files.add reelFile.raw
  upload(names, files, dreamState(name, dreaming())) do (trouble: cstring):
    let news =
      if trouble != "": trouble
      elif dreamFx < 0: cstring(name & ".drm is on the controller, but this WLED has no Dreambox effect yet.")
      else: cstring("The tree is dreaming " & name & " by itself. You can close this page.")
    ($$"installed").textContent = news
    listLoops())

proc startTape() =
  if previewing: preview(false)
  run(true)
  if source == FromVideo and dreaming() < 100: rewindClip()
  clipAt = 0
  spool = Tape()
  tapeClock = clock()
  taping = true
  ($$"tape").textContent = "Stop"

($$"tape").on("click", proc(e: Ev) = (if taping: cut() else: startTape()))
($$"keepOn").on("click", proc(e: Ev) =
  if source == FromVideo and not primed: return
  touched = true                                    # leave the slider where it is
  stopSending()
  startTape()
  keeping = true
  ($$"keepOn").enable(false)
  keepSay "Recording.")
($$"again").on("click", proc(e: Ev) =
  if previewing: preview(false)
  steppedAt = clock()
  replay(not replaying))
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
  stopSending()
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
onHide(proc() = (if sending and hidden(): handBack()))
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

proc preview(yes: bool) =
  previewing = yes
  soloName = ""
  ($$"solo").hidden = not yes
  ($$"preview").textContent = if yes: "Back to the page" else: "Preview it by itself"

proc jobSay(text: string) =
  ($$"jobSay").textContent = cstring(jobNews.join(" ") & " " & text)

proc clipName(f: File): string =
  let whole = $f.name
  result = cleaned(cstring(whole[0 ..< max(1, whole.rfind('.'))]))
  if result.len > 20: result = result[0 ..< 20]
  if result == "": result = "clip"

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
    let last = $($$"soloNames").textContent
    jobSay(if last == "": "" elif dreamFx >= 0: "The tree is playing. Its slider from watching to dreaming is in WLED."
           elif onTree: "The tree is playing." else: "Now playing them as the tree would.")
    if shelf.len > 0 and not onTree:
      ($$"soloMix").value = "0"
      preview(true)
    return
  enter Loading
  jobSay "Opening " & clipName(jobs[0]) & "."
  openClip(jobs[0]) do (ok: bool):
    if not ok: finishJob(clipName(jobs[0]) & " can't be read.")

proc work() =
  ## Each file: record it once through, learn from the recording, send both.
  if job == Idle or job == Sending: return
  let name = clipName(jobs[0])
  case job
  of Loading:
    if source == FromVideo and primed:
      enter Taping
      startTape()
    elif clock() - jobSince > 15000: finishJob(name & " wouldn't play.")
  of Taping:
    if taping: jobSay "Shrinking " & name & ": " & $int((clock() - jobSince) / 1000) & " seconds."
    elif not replaying: finishJob(name & " was interrupted.")
    else:
      reel = loop
      reelFile = loopFile
      enter Learning
      choose(FromLoop)
  of Learning:
    if source != FromLoop: finishJob(name & " was interrupted.")
    elif warming: jobSay "Learning from " & name & "."
    else:
      shelve(name)
      if not onTree:
        finishJob(name & " is ready.")
        return
      enter Sending
      stopSending()
      jobSay "Sending " & name & "."
      var
        names = @[cstring(name & ".gif")]
        files = @[reelFile.raw]
      if dreamFx >= 0:
        names.add cstring(name & ".drm")
        files.add copy.raw
      upload(names, files, if dreamFx >= 0: dreamState(name, 0) else: loopState(name)) do (trouble: cstring):
        listLoops()
        if trouble == "": finishJob(name & " is on the tree.")
        else:
          jobs = @[jobs[0]]                         # the rest would fail too
          finishJob($trouble)
  else: discard

($$"many").on("change", proc(e: Ev) =
  if job != Idle: return
  jobs = e.target.files.all
  jobNews = @[]
  if jobs.len > 0:
    if not wound: ($$"wound").click()
    nextJob())

proc frame() =
  work()
  if previewing: return
  if replaying:
    if not hidden(): playLoop()
    return
  if running and not hidden():
    if taping and not realTime():                       # no need to wait for it
      let began = clock()
      while taping and clock() - began < 30:
        tick()
        record()
    else:
      tick()
      record()
  else: broadcast held                              # or WLED would give up on us
discard every(frame, 40)
discard every(proc() = (if previewing and not hidden(): firmware()), 24)    # WLED's own pace: 42 a second
($$"preview").on("click", proc(e: Ev) =
  if previewing:
    preview(false)
    return
  stopTape()
  if warming or box.seen < 100:
    ($$"previewSay").textContent = "Let it watch for a moment first."
    return
  ($$"previewSay").textContent = ""
  shelve(case source
    of FromFire: "fire"
    of FromSea: "sea"
    of FromVideo, FromLoop: "clip")
  ($$"soloMix").value = cstring($(dreaming() * 255 div 100))
  preview(true))
