## Something to watch: a video, a GIF or a picture that somebody picked.
##
## Phones are fickle about videos. A request to play can be refused, forgotten,
## or undone a moment later, with nothing said. So this never assumes it worked:
## `want` says whether it should be playing, and it's then checked four times a
## second and asked again, or opened again, until it is. If it still isn't,
## `story` says what happened, step by step.
import std/strutils
import browser, giffile, packets

proc play(v: El, no: proc(why: cstring)) {.importjs: "((v, no) => {const p = v.play(); if (p) p.catch(e => no(e.name))})(#, #)".}
proc pause(v: El) {.importjs: "#.pause()".}
proc reload(v: El) {.importjs: "#.load()".}
proc seeking(v: El): bool {.importjs: "#.seeking".}
proc paused(v: El): bool {.importjs: "#.paused".}
proc time(v: El): float {.importjs: "#.currentTime".}
proc rewind(v: El) {.importjs: "#.currentTime = 0".}
proc rate(v: El, x: float) {.importjs: "((v, x) => {v.defaultPlaybackRate = v.playbackRate = x})(#, #)".}
proc error(v: El): int {.importjs: "(v => v.error ? v.error.code : 0)(#)".}
proc trouble(): cstring {.importjs: "(window.trouble || '')".}

const
  Patience = 3000.0               # ms without moving before we call it stuck
  Reopen = 5000.0                 # and before opening it again, up to three times

var
  v: El                           # the video element
  film: GifFile                   # a GIF, which browsers won't hand over
  still = false                   # a picture, which just sits there
  sheet = newCanvas()             # where those are drawn
  ink: Canvas
  due = 0.0                       # when its next frame should show
  pace = 1.0                      # how fast it plays
  rounds = 0                      # times it has come to its end
  address: cstring = ""           # what's open
  opening = false                 # it hasn't reached the player yet
  wanted = false                  # it should be playing
  since, asked, moved, was = 0.0
  dark = 0.0                      # when it went pitch black, after showing something
  lit = false                     # it has shown something
  blacked = false                 # opened again for that, which is worth one try
  reopened = 0
  picks = 0                       # a slow file must not replace a later one
  shape: (int, int)               # the last size we told anyone about
  events: seq[string]
  sized, bad: proc()

proc note(what: string) =
  let line = formatFloat((clock() - since) / 1000, ffDecimal, 1) & " " & what
  if events.len == 0 or events[^1].split(' ', 1)[1] != what: events.add line
  if events.len > 14: events.delete(1)

proc story*(): string = events.join(", ") & (if trouble() == "": "" else: ", " & $trouble())

proc isStill*(): bool = still
proc drawn(): bool = still or film.w > 0
  ## It's on our own sheet, and not in the player.
proc size*(): (int, int) = (if drawn(): (sheet.width, sheet.height) else: (v.videoWidth, v.videoHeight))
proc picture*(): El = (if drawn(): sheet else: v)
proc ready*(): bool = not opening and (drawn() or v.readyState >= 2)
proc settled*(): bool = drawn() or not v.seeking
  ## It is where `rewind` sent it.
proc stuck*(): bool =
  ## It should be moving, and hasn't for a while.
  wanted and not opening and not drawn() and clock() - moved > Patience

proc ask() =
  asked = clock()
  v.play(proc(why: cstring) = note $why)

proc again(why: string) =
  inc reopened
  dark = 0
  note why & ", so opened again"
  v.src = address
  ask()

proc tend() =
  if opening or drawn() or address == "" or hidden(): return
  if not wanted:
    if not v.paused: v.pause()
    return
  let now = clock()
  if dark > 0 and now - dark > Patience:
    blacked = true
    again "went black"
  elif v.time != was:
    if stuck(): note "moving"
    was = v.time
    moved = now
  elif now - moved > Reopen * float(reopened + 1) and reopened < 3:
    again "not moving"
  elif v.paused and now - asked > 400: ask()

proc saw*(brightest: int) =
  ## Tell it how bright the last picture's brightest dot was, 0..255. Phones have
  ## been seen to show one frame and then nothing but black, while saying all is
  ## well. A film may go black too, but seldom in its first second.
  if brightest > 24: lit = true
  if brightest > 0 or blacked or not lit: dark = 0
  elif dark == 0 and v.time < 1: dark = clock()

proc want*(yes: bool) =
  if yes and not wanted: moved = clock()
  wanted = yes
  tend()

proc play*(speed: float) =
  if speed == pace: return
  pace = speed
  v.rate(pace)

proc rewind*() =
  if still: return
  if drawn():
    film.rewind
    discard film.next
    due = clock() + film.delay.float * 10 / pace
  else: v.rewind()

proc time*(): float =
  ## Only good for seeing when it starts again.
  if drawn(): -rounds.float else: v.time

proc step*() =
  ## Before each look at `picture`. A video sees to itself, a GIF needs turning.
  if still or not drawn(): return
  let now = clock()
  if now - due > 1000: due = now                    # it was paused
  while due <= now:
    if not film.next:
      film.rewind
      inc rounds
      if not film.next: return
    due += film.delay.float * 10 / pace
  let img = ink.image(film.w, film.h)
  img.fillWith(film.shades)
  ink.put(img)

proc open*(f: Picked; done: proc(ok: bool)) =
  ## `done` once it's in the player, or can't be.
  if address != "": revoke(address)
  address = ""
  film = GifFile()
  still = false
  opening = true
  since = clock()
  events = @[]
  reopened = 0
  dark = 0
  lit = false
  blacked = false
  shape = (0, 0)
  inc picks
  let pick = picks
  if not v.paused: v.pause()
  note "picked " & $f.kind & " " & $(f.bytes div 1000) & " KB"
  f.inMemory do (url: cstring):
    if pick != picks:
      revoke(url)
      return
    address = url
    if f.isStill:
      shrunk(url, 480, sheet) do (ok: bool):
        if pick != picks: return
        opening = false
        still = ok
        done(ok)
    elif f.isGif:
      fetchBytes(url) do (file: Bytes):
        if pick != picks: return
        opening = false
        film = readGif(file)
        if film.w == 0 or not film.next:
          film = GifFile()
          done(false)
          return
        sheet.width = film.w
        sheet.height = film.h
        ink = sheet.canvas
        due = clock() + film.delay.float * 10 / pace
        rounds = 0
        done(true)
    else:
      opening = false
      was = -1
      moved = clock()
      v.src = url
      done(true)

proc aboutToPick*() =
  ## Somebody is about to pick a file. A phone that won't let a page start a
  ## video by itself will, once it has been touched while a finger is down.
  if address == "": v.reload()

proc begin*(player: El; onSize, onBad: proc()) =
  v = player
  sized = onSize
  bad = onBad
  for name in [cstring"loadeddata", "playing", "pause", "waiting", "stalled"]:
    closureScope:
      let name = name
      v.on(name, proc(e: Ev) = (if address != "" and not drawn(): note $name))
  v.on("loadedmetadata", proc(e: Ev) =
    if address == "" or drawn(): return
    note $v.videoWidth & " x " & $v.videoHeight
    if shape == size(): return                    # only opened again
    shape = size()
    sized())
  v.on("error", proc(e: Ev) =
    if address == "" or drawn(): return
    note "error " & $v.error
    if reopened >= 3: bad()                        # it often works the second time
    else: again "error")
  onHide(proc() = note(if hidden(): "page hidden" else: "page back"))
  onTap(proc() = (if wanted and not opening and not drawn() and v.paused and not stuck(): ask()))
  discard every(tend, 250)

# --- reading a whole video, frame by frame ---

type Reading* {.importc.} = ref object
proc close*(f: Reading) {.importjs: "#.close()".}
proc why*(f: Reading): cstring {.importjs: "(#.why || '')".}
proc scan*(f: Picked, progress: proc(done: float),
          done: proc(times: seq[float], small: seq[Bytes], w, h: int, film: Reading)) {.importjs: """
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
      // Keep asking until it really moves: a phone can drop a request.
      await new Promise((yes, no) => {
        const began = Date.now();
        const ask = () => v.play().catch(e => {if (e.name === 'NotAllowedError') progress(-1)});
        document.addEventListener('click', ask, true);
        const timer = setInterval(() => {
          const over = v.currentTime > 0, late = Date.now() - began > 90000;
          if (v.paused && !over) ask();
          if (over || late || v.error) {
            clearInterval(timer); document.removeEventListener('click', ask, true);
            over ? yes() : no(v.error || new Error('it would not play'))}}, 400);
        ask()});
      v.playbackRate = 2;
      await new Promise(end => {
        let over = false; const stop = () => {over = true; end()};
        v.addEventListener('ended', stop, {once: true});
        let seen = Date.now(), at = v.currentTime;
        const watch = setInterval(() => {            // a phone may pause it, or lose it
          if (over) return clearInterval(watch);
          if (v.currentTime !== at) {at = v.currentTime; seen = Date.now()}
          else if (Date.now() - seen > 15000) {film.why = 'it stopped part of the way through'; times.length = 0; stop()}
          else if (v.paused && !v.ended) v.play().catch(() => {})}, 500);
        const next = v.requestVideoFrameCallback
          ? () => v.requestVideoFrameCallback((_, m) => {if (over) return; take(m.mediaTime); if (times[times.length - 1] > 90) stop(); else next()})
          : () => requestAnimationFrame(() => {if (over) return; take(v.currentTime); next()});
        next();
      });
      v.pause();
    } catch (e) { film.why = (e && (e.message || e.name || 'code ' + e.code)) || 'unknown'; times.length = 0; }
    done(times, small, film.w || 0, film.h || 0, film);
  })(#, #, #)""".}
proc pictures*(f: Reading, at: seq[float], each: proc(k: int, grey: seq[int]), done: proc()) {.importjs: """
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
