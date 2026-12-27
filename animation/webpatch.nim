## The preview page's engine. Built by build.nims.
import core, tree, hooks, pipeline, patch, patches
const
  Fine = 60                                      # how finely the dots are drawn, each way
  map = static(treeMap(staticRead(treeFile)))
  palettes = static([
    palette([0x001030'u32, 0x0060a0, 0x20c0b0, 0x402080]),
    palette([0x200000'u32, 0xa01800, 0xff6000, 0xffd060]),
    palette([0xff2050'u32, 0xffa000, 0x20d060, 0x2060ff, 0xa030ff]),
    palette([0xffb060'u32, 0xffd8a0, 0xfff0d8, 0xffc070])])
var
  p: Player
  now: Patch
  lights {.exportc: "treeLights".}: array[MaxLights * 3, float32]
  colours {.exportc: "treeColours".}: array[MaxLights * 3, float32]
  cells {.exportc: "treeCells".}: array[MaxCells * 3, float32]
  field {.exportc: "treeField".}: array[Fine * Fine * 3, float32]
  spots {.exportc: "treeSpots".}: array[MaxLights * 2, float32]
  bytes {.exportc: "treeFrame".}: array[MaxCells * 3, uint8]       # sRGB. The top row is the back of the tree
proc names[E: enum](e: typedesc[E]): string =
  for v in E: result.add $v & ","
template edit() = p.fit(now)
template l(at: int): untyped = now.layers[at]
template hookAt(at, group, which: int): untyped =
  ## Group 0 is the layer's own hooks, and 1 on are its stages.
  (if group == 0: addr l(at).hooks[Knobs(which)] else: addr l(at).stages[group - 1].hooks[which])[]
proc treeStart(): int {.exportc.} =
  for i in 0 ..< map.n:
    lights[3 * i] = map.x[i]
    lights[3 * i + 1] = map.y[i]
    lights[3 * i + 2] = map.z[i]
  map.n
proc treePatches(): cstring {.exportc.} =
  var r = ""
  for n in patchNames: r.add n & ","
  cstring(r)
proc treeReady(which: int) {.exportc.} =
  now = ready(which)
  p.start(now)
proc treeCount(): int {.exportc.} = now.layers.len
proc treeWide(): int {.exportc.} = now.cells
proc treeWideSet(n: int) {.exportc.} = now.cells = n
proc treeAdd() {.exportc.} =
  now.layers.add layer(sSea, mix = Lighten, stages = [stage(Spots)])
  edit()
proc treeDrop(at: int) {.exportc.} =
  now.layers.delete at
  p.start(now)
proc treeGet(at, what: int): int {.exportc.} =
  case what
  of 0: ord(l(at).source)
  of 1: l(at).palette
  of 3: ord(l(at).straight)
  else: ord(l(at).mix)
proc treeSet(at, what, v: int) {.exportc.} =
  case what
  of 0: l(at).source = Source(v)
  of 1: l(at).palette = v
  of 3: l(at).straight = v == 1
  else: l(at).mix = Mix(v)
  edit()
proc treeStages(at: int): int {.exportc.} = l(at).stages.len
proc treeKind(at, i: int): int {.exportc.} = ord(l(at).stages[i].kind)
proc treeDither(at, i: int): int {.exportc.} = ord(l(at).stages[i].dither)
proc treeDitherSet(at, i, v: int) {.exportc.} = l(at).stages[i].dither = Dither(v)
proc treeStageAdd(at, kind: int) {.exportc.} =
  ## Before the dots, if they're last: that's nearly always what's wanted.
  let last = l(at).stages.len > 0 and l(at).stages[^1].kind == Spots
  l(at).stages.insert(stage(Kind(kind)), l(at).stages.len - ord(last))
  edit()
proc treeStageDrop(at, i: int) {.exportc.} =
  l(at).stages.delete i
  edit()
proc treeStageUp(at, i: int) {.exportc.} =
  swap(l(at).stages[i], l(at).stages[i - 1])
  edit()
proc treeHook(at, group, which, what: int): float {.exportc.} =
  let h = hookAt(at, group, which)
  case what
  of 0: h.lo.float
  of 1: h.hi.float
  of 2: h.at.float
  of 3: ord(h.by).float
  else: h.depth.float
proc treeHookSet(at, group, which, what: int; v: float) {.exportc.} =
  template h: untyped = hookAt(at, group, which)
  case what
  of 2: h.at = v.float32
  of 3: h.by = Mover(int(v))
  else: h.depth = v.float32
proc treeLfo(which, what: int): float {.exportc.} =
  let l = now.movers.lfos[Mover(which + 1)]
  if what == 0: ord(l.shape).float else: l.rate.float
proc treeLfoSet(which, what: int; v: float) {.exportc.} =
  if what == 0: now.movers.lfos[Mover(which + 1)].shape = Shape(int(v))
  else: now.movers.lfos[Mover(which + 1)].rate = v.float32
proc treeInput(which: int; v: float) {.exportc.} =
  now.movers.inputs[Mover(ord(TouchX) + which)] = v.float32
proc treeFramePut() {.exportc.} =
  p.frames.wide = now.cells
  p.frames.high = now.cells
  for i in 0 ..< now.cells * now.cells:
    template lin(b: uint8): float32 = (let v = float32(b) / 255; v * v)
    let q = Ink(r: lin(bytes[3 * i]), g: lin(bytes[3 * i + 1]), b: lin(bytes[3 * i + 2]))
    p.frames.px[i] = Ink(r: q.r, g: q.g, b: q.b, a: q.bright)
proc treePlay(ms: float; watched: int; alone: bool) {.exportc.} =
  var was: seq[Source]
  for l in now.layers: was.add l.source
  if alone:
    for i, l in now.layers.mpairs:
      if i != watched: l.source = Off
  p.watched = watched
  p.play(now, map, palettes, int64(ms * 1000))
  for i, l in now.layers.mpairs: l.source = was[i]
  for i in 0 ..< map.n:
    colours[3 * i] = p.lights[i].r
    colours[3 * i + 1] = p.lights[i].g
    colours[3 * i + 2] = p.lights[i].b
proc treeSeen(i: int): int {.exportc.} =
  ## The watched layer's canvas after stage `i`; 0 is the source. Gives its width.
  if i >= p.seen.len: return 0
  for j in 0 ..< p.seen[i].wide * p.seen[i].high:
    let c = p.seen[i].px[j]
    cells[3 * j] = c.r
    cells[3 * j + 1] = c.g
    cells[3 * j + 2] = c.b
  p.seen[i].wide
proc treeDots(at: int) {.exportc.} =
  ## The dots that end a layer, drawn out finely just for looking at.
  let s = l(at).stages[^1]
  let dots = Dots(size: s.hooks[0].now(now.movers), soft: s.hooks[1].now(now.movers), swell: s.hooks[2].now(now.movers))
  for y in 0 ..< Fine:
    for x in 0 ..< Fine:
      let
        c = p.seen[^1].see(dots, (float32(x) + 0.5) / Fine, (float32(y) + 0.5) / Fine)
        i = 3 * (y * Fine + x)
      field[i] = c.r
      field[i + 1] = c.g
      field[i + 2] = c.b
proc treeLook() {.exportc.} =
  for i in 0 ..< map.n:
    spots[2 * i] = fract(p.spots[i].u)
    spots[2 * i + 1] = fract(p.spots[i].v)
