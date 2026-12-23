## The few bits of the browser that the page needs, and of WLED's own web
## interface. Everything here is one JavaScript call, or a very short script.
import packets

type
  Style* {.importc.} = ref object
    opacity*: cstring
  Rect* {.importc.} = ref object
    left*, top*, width*, height*: float
  Raw* {.importc.} = ref object
  Socket* {.importc.} = ref object
    readyState*, bufferedAmount*: int
  Image* {.importc.} = ref object
    data*: Raw
  Canvas* {.importc.} = ref object
    imageSmoothingEnabled*: bool
  Picked* {.importc.} = ref object
  Files* {.importc.} = ref object
  El* {.importc.} = ref object
    value*, defaultValue*, textContent*, src*: cstring
    checked*, hidden*: bool
    width*, height*, clientWidth*, readyState*, videoWidth*, videoHeight*: int
    style*: Style
    files*: Files
  Ev* {.importc.} = ref object
    target*: El
    clientX*, clientY*: float
    pointerId*: int
  Timer* {.importc.} = ref object

proc `$$`*(id: cstring): El {.importjs: "document.getElementById(#)".}
proc all*(e: El, css: cstring): seq[El] {.importjs: "Array.from(#.querySelectorAll(#))".}
proc on*(e: El, name: cstring, f: proc(e: Ev)) {.importjs: "#.addEventListener(#, #)".}
proc close*(s: Socket) {.importjs: "#.close()".}
proc onHide*(f: proc()) {.importjs: "document.addEventListener('visibilitychange', #)".}
proc onLeave*(f: proc()) {.importjs: "addEventListener('pagehide', #)".}
proc onResize*(f: proc()) {.importjs: "addEventListener('resize', #)".}
proc click*(e: El) {.importjs: "#.click()".}
proc pressed*(e: El, yes: bool) {.importjs: "#.setAttribute('aria-pressed', #)".}
proc toggle*(e: El, class: cstring, yes: bool) {.importjs: "#.classList.toggle(#, #)".}
proc setVar*(e: El, name: cstring, v: int) {.importjs: "#.style.setProperty(#, #)".}
proc rect*(e: El): Rect {.importjs: "#.getBoundingClientRect()".}
proc canvas*(e: El): Canvas {.importjs: "#.getContext('2d', {willReadFrequently: true})".}
proc image*(c: Canvas, w, h: int): Image {.importjs: "#.createImageData(@)".}
proc put*(c: Canvas, i: Image) {.importjs: "#.putImageData(#, 0, 0)".}
proc blacken*(i: Image) {.importjs: "new Uint32Array(#.data.buffer).fill(0xff000000)".}
proc whenSeen*(e: El, f: proc(yes: bool)) {.importjs: "((e, f) => new IntersectionObserver(l => f(l[l.length - 1].isIntersecting)).observe(e))(#, #)".}
proc get*(c: Canvas, w, h: int): Image {.importjs: "#.getImageData(0, 0, #, #)".}
proc draw*(c: Canvas, v: El, sx, sy, sw, sh: float, w, h: int) {.importjs: "#.drawImage(#, #, #, #, #, 0, 0, #, #)".}
proc `[]`*(b: Raw, i: int): int {.importjs: "#[#]".}
proc `[]=`*(b: Raw, i: int, v: float) {.importjs: "#[#] = #".}
proc first*(f: Files): Picked {.importjs: "(#[0] || null)".}
proc url*(f: Picked): cstring {.importjs: "URL.createObjectURL(#)".}
proc kind*(f: Picked): cstring {.importjs: "(#.type || 'unknown')".}
proc bytes*(f: Picked): int {.importjs: "#.size".}
proc isStill*(f: Picked): bool {.importjs: "/^image\\/(?!gif)/.test(#.type)".}
proc shrunk*(url: cstring, most: int, onto: El, done: proc(ok: bool)) {.importjs: """
  ((url, most, onto, done) => {
    // Draws a picture onto a canvas, no longer than `most` either way.
    const i = new Image();
    i.onerror = () => done(false);
    i.onload = () => {
      const k = Math.min(1, most / Math.max(i.naturalWidth, i.naturalHeight));
      onto.width = Math.max(1, Math.round(i.naturalWidth * k)); onto.height = Math.max(1, Math.round(i.naturalHeight * k));
      const c = onto.getContext('2d', {willReadFrequently: true});
      c.fillStyle = 'black'; c.fillRect(0, 0, onto.width, onto.height);
      c.drawImage(i, 0, 0, onto.width, onto.height);
      done(i.naturalWidth > 0)};
    i.src = url})(#, #, #, #)""".}
proc isGif*(f: Picked): bool {.importjs: "(#.type === 'image/gif')".}
proc name*(f: Picked): cstring {.importjs: "(#.name)".}
proc all*(f: Files): seq[Picked] {.importjs: "Array.from(#)".}
proc fillWith*(i: Image, b: Bytes) {.importjs: "#.data.set(#)".}
proc revoke*(u: cstring) {.importjs: "URL.revokeObjectURL(#)".}
proc inMemory*(f: Picked, done: proc(url: cstring)) {.importjs: """
  ((f, done) => {
    // Phones tidy away what you picked, sometimes before it's been read. Keep a copy.
    const own = () => done(URL.createObjectURL(f));
    if (f.size > 150e6) return own();
    f.arrayBuffer().then(b => done(URL.createObjectURL(new Blob([b], {type: f.type}))), own);
  })(#, #)""".}
proc controls*(v: El, yes: bool) {.importjs: "#.controls = #".}
proc onTap*(f: proc()) {.importjs: """
  (f => ['click', 'touchend'].forEach(e => document.addEventListener(e, f, true)))(#)""".}
proc fill*(e: El, r, g, b: float) {.importjs: "#.style.background = 'rgb(' + [#, #, #].join(' ') + ')'".}
proc paintStrip*(e: El, css: cstring) {.importjs: "#.style.background = #".}
proc enable*(e: El, yes: bool) {.importjs: "#.disabled = !(#)".}
proc ink*(c: Canvas, r, g, b: int) {.importjs: "#.fillStyle = 'rgb(' + [#, #, #].join(' ') + ')'".}
proc slab*(c: Canvas, x, y, w, h: int) {.importjs: "#.fillRect(@)".}
proc dot*(c: Canvas, x, y, r: float) {.importjs: "((c, x, y, r) => {c.beginPath(); c.arc(x, y, r, 0, 7); c.fill()})(#, #, #, #)".}
proc newBytes*(n: int): Raw {.importjs: "new Uint8Array(#)".}
proc served*(): bool {.importjs: "(location.protocol === 'http:')".}
type Message* {.importc.} = ref object               # bytes or text, the socket doesn't mind
proc raw*(b: Bytes): Raw {.importjs: "Uint8Array.from(#)".}
proc message*(b: Raw): Message {.importjs: "(#)".}
proc message*(s: cstring): Message {.importjs: "(#)".}
proc post*(to: cstring, b: Raw, done: proc(trouble: cstring)) {.importjs: """
  ((to, b, done) => fetch('/lights?to=' + encodeURIComponent(to), {method: 'POST', body: b})
    .then(async r => done(r.ok ? '' : await r.text()), () => done('The bridge has stopped.')))(#, #, #)""".}
proc tellWled*(json: cstring, done: proc(trouble: cstring)) {.importjs: """
  ((json, done) => fetch('/json/state', {method: 'POST', headers: {'Content-Type': 'application/json'},
      body: json, keepalive: true, signal: AbortSignal.timeout ? AbortSignal.timeout(5000) : undefined})
    .then(r => done(r.ok ? '' : 'error ' + r.status), () => done('no answer')))(#, #)""".}
proc probe*(done: proc(version: float, arch, about: cstring, freeKB: int)) {.importjs: """
  (done => (async () => {
      for (let tries = 0; ; tries++) try {            // it's busy now and then
        const r = await fetch('/json/info', {cache: 'no-store', signal: AbortSignal.timeout ? AbortSignal.timeout(5000) : undefined});
        if (r.ok || r.status === 404) return await r.json(); else throw new Error(r.status)
      } catch (e) {if (tries === 3 || e instanceof SyntaxError) throw e; await new Promise(r => setTimeout(r, 1000))}})()
    .then(i => done(parseFloat(i.ver) || 0, i.arch || '', 'WLED ' + i.ver + (i.release ? ', ' + i.release : '') + (i.brand && i.brand !== 'WLED' ? ', ' + i.brand : '') + (i.u && i.u.Dreambox ? ', Dreambox firmware ' + String(i.u.Dreambox[0]).split(':')[0] : ''), i.fs ? i.fs.t - i.fs.u : 0), () => done(-1, '', '', 0)))(#)""".}
proc open*(heard: proc()): Socket {.importjs: """
  (heard => {const s = new WebSocket('ws://' + location.host + '/ws'); s.onmessage = e => {if (e.data === 'pong') heard()}; return s})(#)""".}
proc send*(s: Socket, m: Message) {.importjs: "#.send(#)".}
proc send*(s: Socket, b: cstring) {.importjs: "#.send(#)".}
proc upload*(names: seq[cstring], files: seq[Raw], state: cstring, done: proc(trouble: cstring, freeKB: int)) {.importjs: """
  (async (names, files, state, done) => {
    // Nothing is taken on trust: WLED says yes to a file before it has tried to store it.
    const rest = ms => new Promise(r => setTimeout(r, ms));
    const ask = (path, ms, more) => fetch(path, {cache: 'no-store', signal: AbortSignal.timeout ? AbortSignal.timeout(ms) : undefined, ...more});
    const firmly = async (path, more) => {           // it's too busy now and then
      for (let tries = 0; ; tries++) try {
        const r = await ask(path, 8000, more); if (!r.ok) throw new Error('error ' + r.status); return await r.json()
      } catch (e) {if (tries === 3) throw e; await rest(1000)}};
    const tell = s => firmly('/json/state', {method: 'POST', headers: {'Content-Type': 'application/json'}, body: s});
    const sizes = async () => new Map((await firmly('/edit?func=list')).map(f => [f.name.replace('/', ''), f.size]));
    const free = async () => {const {fs} = await firmly('/json/info'); return fs.t - fs.u};
    let trouble = '', left = -1;
    try {
      const had = await sizes(), need = files.reduce((sum, file, i) => sum + file.length - (had.get(names[i]) || 0), 0) / 1000;
      left = await free();
      if (need > left - 100) throw new Error('it needs ' + Math.ceil(need) + ' KB and there is room for ' + Math.max(0, Math.floor(left - 100)) + '. Delete something at /edit');
      if (state) {await tell('{"seg":{"id":0,"fx":0}}'); await rest(1500)}      // let go of any old file first
      for (const [i, file] of files.entries()) {
        const form = new FormData();
        form.append('data', new Blob([file]), names[i]);
        const sent = await ask('/upload', 90000, {method: 'POST', body: form});
        if (!sent.ok) throw new Error('WLED refused ' + names[i] + ', ' + await sent.text());
        if ((await sizes()).get(names[i]) !== file.length) throw new Error('not all of ' + names[i] + ' arrived');
      }
      await rest(500);
      if (state) await tell(state);
      left = await free();
    } catch (e) { trouble = 'That did not get through: ' + (e.name === 'TimeoutError' ? 'no answer' : e.message) + '.'; }
    done(trouble, left);
  })(#, #, #, #)""".}
proc freeze*(yes: bool) {.importjs: "for (const e of document.querySelector('main').children) if (!e.classList.contains('stick')) e.inert = #".}
  ## Everything but the picture stops listening.
proc effects*(done: proc(names: seq[cstring])) {.importjs: """
  (done => fetch('/json/effects').then(r => r.json()).then(l => done(l.map(e => e.split(String.fromCharCode(64))[0])), () => done([])))(#)""".}
proc toBytes*(s: string): Bytes =
  for c in s: result.add uint8(c)
proc loops*(done: proc(names: seq[cstring])) {.importjs: """
  (done => fetch('/edit?func=list', {cache: 'no-store'}).then(r => r.json())
    .then(l => done(l.map(f => f.name.replace('/', '')).filter(n => n.endsWith('.gif') && n !== 'blink.gif').sort()), () => {}))(#)""".}
proc fetchBytes*(path: cstring, done: proc(b: Bytes)) {.importjs: """
  ((path, done) => fetch(path, {cache: 'no-store'}).then(r => r.ok ? r.arrayBuffer() : new ArrayBuffer(0))
    .then(b => done(Array.from(new Uint8Array(b))), () => done([])))(#, #)""".}
proc empty*(e: El) {.importjs: "#.replaceChildren()".}
proc addButton*(e: El, value, text: cstring, f: proc(e: Ev)) {.importjs: """
  ((e, value, text, f) => {const b = document.createElement('button'); b.value = value; b.textContent = text;
    b.setAttribute('aria-pressed', 'false'); b.addEventListener('click', f); e.append(b)})(@)""".}
proc search*(done: proc(names, addresses: seq[cstring])) {.importjs: """
  (done => fetch('/wleds').then(r => r.json())
    .then(l => done(l.map(w => w.name), l.map(w => w.address)), () => done([], [])))(#)""".}
proc keep*(id, value: cstring) {.importjs: "((k, v) => {try {localStorage.setItem('dreambox-' + k, v)} catch {}})(#, #)".}
proc kept*(id: cstring): cstring {.importjs: "((k) => {try {return localStorage.getItem('dreambox-' + k) || ''} catch {return ''}})(#)".}
proc newCanvas*(): El {.importjs: "document.createElement('canvas')".}
proc every*(f: proc(), ms: int): Timer {.importjs: "setInterval(#, #)".}
proc stop*(t: Timer) {.importjs: "clearInterval(#)".}
proc clock*(): float {.importjs: "performance.now()".}
proc hidden*(): bool {.importjs: "(document.hidden)".}
proc wantsStill*(): bool {.importjs: "matchMedia('(prefers-reduced-motion:reduce)').matches".}
proc seed*(): uint32 {.importjs: "(Date.now() % 2147483647 + 1)".}
proc num*(s: cstring): int {.importjs: "(+#)".}
proc pretty*(n: int): cstring {.importjs: "#.toLocaleString()".}

proc later*(f: proc(), ms = 30) {.importjs: "setTimeout(#, #)".}
