## Does every target dream the same dream? Compare the output of
##   nim c -r same.nim    and    nim js -d:nodejs -r same.nim
import dreambox, dither, gif, packets, player, seed, stage, tape, tree

var d = initDice(1234)

proc check(name: string; shape: Shape; across: int; how: Dither) =
  let box = newBox(shape, 5)
  var
    a, b, c = newSeq[uint8](shape.len)
    light = newSeq[Real](shape.len)
    debt: Debt
    hash = 7
  a.noise(d, 5)
  for t in 0 ..< 200:                            # a drifting blob, no sin or exp
    for i in 0 ..< shape.len:
      let (u, v) = ((i mod across + t) mod across - across div 2, i div across - 15)
      light[i] = 40 / Real(40 + u * u + v * v)
    light.dither(b, 5, how, shape, debt, d)
    box.learn(a, b)
    swap(a, b)
  for _ in 0 ..< 200:
    box.dream(a, b, c, 0.01, d)
    swap(a, b)
    for v in a: hash = (hash * 31 + v.int) mod 1_000_003
  echo name, " ", how, " ", hash
  let file = box.squeeze(20_000).pack(shape, Look(fps: 20, cellOf: @[0]))
  var player = Player(dice: d)
  doAssert player.open(file)
  hash = file.len
  for v in file: hash = (hash * 31 + v.int) mod 1_000_003
  for _ in 0 ..< 100:
    player.dream(file, a, b, c, 0.01)
    swap(a, b)
    for v in a: hash = (hash * 31 + v.int) mod 1_000_003
  d = player.dice
  echo name, " ", how, " squeezed ", hash

proc checkStage(clump: int; how: Dither) =
  ## A clip, its dream, and everything between, as the controller plays them.
  let shape = initTree(900 div clump, 15, 11.5, 1.6, 0).shape
  let box = newBox(shape, 7)
  var
    frames: seq[Bytes]
    delays: seq[int]
    a, b = newSeq[uint8](shape.len)
  for t in 0 ..< 60:
    var rgb = newSeq[uint8](2700)
    for i in 0 ..< 900:
      let v = max(0, 255 - abs((i div clump * clump + t * 15) mod 300 - 150) * 3)
      rgb[i * 3] = uint8(v)
      rgb[i * 3 + 1] = uint8(v div 2)
      rgb[i * 3 + 2] = uint8(v div 7)
    frames.add rgb
    delays.add 4 + t mod 3
  let loop = initLoop(frames, delays, 30, 30)
  let clip = loop.gif
  var look = Look(fps: 25, dither: how, shades: 3, clipSize: clip.len)
  for i in 0 ..< 900: look.cellOf.add(if i < 20: Off else: (899 - i) div clump)
  for v in 0 .. 6:
    look.bright[v] = v / 6
    look.colours[v] = [uint8(v * 40), uint8(v * 20), uint8(255 - v * 30)]
  for i, ink in loop.palette: look.levelOf[i] = ink[0].int div 37
  for _ in 1 .. 5:
    for f in loop.frames:
      for i in 0 ..< shape.len: b[i] = uint8(look.levelOf[f[899 - i * clump]])
      box.learn(a, b)
      swap(a, b)
  var s = Stage(file: box.squeeze(20_000).pack(shape, look))
  proc fetch(at: int; into: var Bytes): int =
    result = max(0, min(into.len, clip.len - at))
    for i in 0 ..< result: into[i] = clip[at + i]
  doAssert s.open(99, clip.len, fetch) and s.hasClip
  var hash = 7
  for t in 0 ..< 300:
    s.step(min(255, t), fetch)
    for i in 0 ..< 900:
      let c = s.colour(i, t mod 256)
      hash = (hash * 31 + c[0].int * 7 + c[1].int * 3 + c[2].int) mod 1_000_003
  echo "stage ", clump, " ", how, " ", hash

proc checkTape() =
  ## Six seconds of a dot going round every two: with the seam hidden, five.
  var t: Tape
  for i in 0 ..< 150:
    var rgb = newSeq[uint8](2700)
    let at = (i * 18) mod 900
    for c in 0 .. 2: rgb[at * 3 + c] = 255
    t.add(rgb, i.float * 40)
  let whole = t.keep(30, 30, seam = 25)
  doAssert abs(whole.seconds - 5) < 0.05 and whole.file.opened.frames == whole.loop.frames
  let room = whole.file.len div 3
  doAssert t.keep(30, 30, room = room, seam = 25, shorten = true).file.len <= room
  doAssert t.len == 150 and Tape().keep(30, 30).file.len == 0
  var hash = 7
  for b in whole.file: hash = (hash * 31 + b.int) mod 1_000_003
  echo "tape ", hash

checkTape()
for how in Dither: checkStage(if how in {Bayer, Time}: 1 else: 5, how)
for how in Dither: check("panel", panel(48, 30), 48, how)
for how in Dither: check("tree", initTree(900, 15, 11.5, 1.6, 0).shape, 30, how)
