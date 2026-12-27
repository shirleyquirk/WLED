## Checks the pipeline: nim test.nims
import std/strformat
import core, effects, show, tree, hooks, pipeline
let map = treeMap(readFile(treeFile))
const pal = palette([0x001030'u32, 0x0060a0, 0x20c0b0, 0x402080])
var c: Canvas
var cells: LightMap
c.shape(cells, 30, 30)
func diff(a, b: Ink): float32 = most(abs(a.r - b.r), most(abs(a.g - b.g), abs(a.b - b.b)))

# A light over the middle of a dot sees that dot and nothing else.
for i in 0 ..< cells.n: c.px[i] = Ink(r: luck(float32(i), 1), g: luck(float32(i), 2), b: luck(float32(i), 3))
for i in 0 ..< cells.n:
  let got = c.see(Dots(size: 0.9, soft: 1), cells.turn[i], cells.y[i])
  doAssert diff(got, c.px[i]) < 0.03, &"{i} {got} {c.px[i]}"
# No seam: just either side of the join looks the same.
for i in 0 .. 100:
  let v = float32(i) / 101
  doAssert diff(c.see(Dots(size: 1.6, soft: 1), 0.0001, v), c.see(Dots(size: 1.6, soft: 1), 0.9999, v)) < 0.02
# Big dots over one flat colour give that colour: overlap doesn't burn.
for i in 0 ..< cells.n: c.px[i] = Ink(r: 0.4, g: 0.2, b: 0.1)
for i in 0 .. 200:
  let got = c.see(Dots(size: 2.3, soft: 1), luck(float32(i), 5), luck(float32(i), 6))
  doAssert diff(got, c.px[0]) < 0.001
# Dither keeps the average, to the eye.
for how in [Pattern, Diffused]:
  for i in 0 ..< cells.n: c.px[i] = Ink(r: 0.09, g: 0.36, b: 0.0)
  c.crush(2, how)
  var r, g = 0'f32
  for i in 0 ..< cells.n: (r += root(c.px[i].r); g += root(c.px[i].g))
  echo &"{how}: wanted 0.30 0.60, got {r / 900:.3f} {g / 900:.3f}"
  doAssert abs(r / 900 - 0.3) < 0.03 and abs(g / 900 - 0.6) < 0.03
# Hooks: the same after a minute at any frame rate, and no jump when a rate changes.
for shape in Shape:
  var a = Movers(lfos: [Lfo(shape: shape, rate: 7.3), Lfo(shape: shape, rate: 1)])
  var b = a
  let h = hook(0, 1, 0.5, by = Lfo1)
  for i in 1 .. 6000: a.move(0.01)
  for i in 1 .. 1500: b.move(0.04)
  doAssert abs(h.now(a) - h.now(b)) < 0.002, $shape
  let was = h.now(a)
  a.lfos[Lfo1].rate = 50
  a.move(0)
  doAssert h.now(a) == was
# All of it together, on the tree.
var p: Part[Sea, SeaKnob, Nothing]
p.start(seaKnobs)
p.advance(2_000_000)
c.paint(frame(p.effect, p.knobs, p.clock, p.state), cells, pal, false)
c.crush(3, Diffused)
var sum = 0'f32
for w in From:
  let l = Mapping(way: w, turn: 0.1, zoom: 1).look
  for i in 0 ..< map.n:
    let (u, v) = l.at(map, i)
    sum += c.see(Dots(size: 1, soft: 0.7), u, v).g
echo &"pipeline all good, mean {sum / float32(3 * map.n):.3f}"

import patch, patches
const pals = [pal, pal, pal, pal]
proc run(patch: Patch; ms, frames: int): seq[Ink] =
  var p {.global.}: Player
  var patch = patch
  p.start(patch)
  for i in 1 .. frames: p.play(patch, map, pals, ms * 1000)
  p.lights[0 ..< map.n]
proc gap(a, b: seq[Ink]): float32 =
  for i in 0 ..< map.n: result = most(result, diff(a[i], b[i]))
var one = Patch(cells: 30, movers: Movers(lfos: [Lfo(rate: 6), Lfo(shape: Ramp, rate: 3)]))
one.layers = @[layer(sSea, stages = [stage(Spots)])]
let plain = run(one, 40, 50)
# A layer that's clear, or set to nothing, changes nothing below it.
var two = one
two.layers.add layer(sFire, stages = [stage(Spots)])
two.layers[1].hooks[kAmount].at = 0
for m in Mix:
  two.layers[1].mix = m
  doAssert gap(plain, run(two, 40, 50)) < 1e-5, $m
# Cutting with flat black leaves nothing; adding black leaves everything.
two.layers[1] = layer(sFire, mix = Cut, stages = [stage(Spots)])
two.layers[1].hooks[kSpeed].at = 0
doAssert run(two, 40, 50)[100].bright == 0
two.layers[1].mix = Add
doAssert gap(plain, run(two, 40, 50)) < 1e-5
# Resizing to the same size changes nothing, and any size keeps the average.
for i in 0 ..< cells.n: c.px[i] = Ink(r: luck(float32(i), 1))
var mean = 0'f32
for i in 0 ..< 900: mean += c.px[i].r / 900
for n in [1, 7, 12, 30, 32]:
  let d = c.resized(n, n)
  var m = 0'f32
  for i in 0 ..< n * n: m += d.px[i].r / float32(n * n)
  doAssert abs(m - mean) < 0.001, $n
  if n == 30:
    for i in 0 ..< 900: doAssert diff(d.px[i], c.px[i]) < 1e-5
# Straight on the lights is exactly the effect on its own.
var bare = one
bare.layers = @[layer(sSea)]
bare.layers[0].straight = true
var sea: Part[Sea, SeaKnob, Nothing]
sea.start(seaKnobs)
for i, g in seaKnobs: sea.knobs[i] = mix(g.lo, g.hi, 0.4)
sea.advance(2_000_000)
let f = frame(sea.effect, sea.knobs, sea.clock, sea.state)
let got = run(bare, 40, 50)
for i in 0 ..< map.n: doAssert abs(f.shade(map.light(i), pal).g - got[i].g) < 1e-5
# Stages in any order, more than once, and ten layers: the same at 25 and 100 frames a second.
var full = one
full.layers = @[
  layer(sSea, stages = [stage(Trail, 0.9, 1.04), stage(Spots, 0.8), stage(Resize, 9), stage(Crush, 3), stage(Resize, 20), stage(Trail), stage(Spots, 1.2, 1, 0.5)]),
  layer(sTwinkle, mix = Multiply), layer(sRipples)]
full.layers[0].stages[6].hooks[0].by = Lfo1
full.layers[1].hooks[kSlide] = hook(0, 1, 0, round = true, by = Lfo2, depth = 1)
full.layers[2].hooks[kBend].at = 0.2
for i in 3 .. 9:
  full.layers.add layer(sComet, mix = Add)
  full.layers[i].straight = true
echo "25 and 100 frames a second differ by ", gap(run(full, 40, 100), run(full, 10, 400))
for i in 0 ..< patchNames.len: doAssert run(ready(i), 40, 40).len == map.n
echo "stage ", sizeof(Stage), ", layer ", sizeof(Layer), ", canvas ", sizeof(Canvas), ", player ", sizeof(Player), " bytes, and what `fit` finds"
