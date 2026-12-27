## Checks the effects on their own: the same at any frame rate, and no jumps.
import std/[times, monotimes, strformat]
import core, effects, show, tree
let map = treeMap(readFile(treeFile))
const pal = palette([0x001030'u32, 0x0060a0, 0x20c0b0, 0x402080])
type Frame = array[MaxLights, Colour[float32]]
proc draw[E, K, S](p: var Part[E, K, S]): Frame =
  let f = frame(p.effect, p.knobs, p.clock, p.state)
  map.eachBlock(first, n):
    var px: Pixels
    f.shadeBlock(map, pal, first, n, px, 1)
    for i in 0 ..< n: result[first + i] = px[i]
proc far(a, b: Frame): float =
  for i in 0 ..< map.n:
    result = max(result, max(abs(a[i].r - b[i].r), max(abs(a[i].g - b[i].g), abs(a[i].b - b[i].b))))
proc mean(a: Frame): float =
  for i in 0 ..< map.n: result += a[i].r + a[i].g + a[i].b
  result /= float(3 * map.n)

proc check[E, K, S](name: string; effect: E; knobs: array[K, Knob]; s: S) =
  var a, b: Part[E, K, S]
  a.start(knobs); b.start(knobs)
  # Ten seconds at 100 frames a second, and at 25: the same picture?
  for i in 1 .. 1000: a.advance(10_000)
  for i in 1 .. 250: b.advance(40_000)
  let pa = a.draw
  doAssert far(pa, b.draw) == 0, name & ": depends on the frame rate"
  doAssert mean(pa) > 0.002, name & ": dark"
  # After 60 days, a speed change must not move anything until time passes.
  a.clock.us += 60 * 86400 * 1_000_000'i64
  a.advance(0)
  let before = a.draw
  a.speed = 3
  a.advance(0)
  doAssert far(before, a.draw) == 0, name & ": jumps when the speed changes"
  a.speed = 1
  a.advance(1000)
  let small = far(before, a.draw)
  echo &"{name:8} mean {mean(pa):.3f}  1 ms moves {small:.3f}  state {sizeof(S)} bytes"
check("Sea", Sea(), seaKnobs, Nothing())
check("Comet", Comet(), cometKnobs, Nothing())
check("Twinkle", Twinkle(), twinkleKnobs, Nothing())
check("Ripples", Ripples(), rippleKnobs, Nothing())
check("Aurora", Aurora(), auroraKnobs, Nothing())
check("Fire", Fire(), fireKnobs, FireState())
# Dither: the average over 256 frames is right to a fraction of a step.
var o = Output(brightness: 0.01)
var wire: array[MaxLights * 3, uint8]
var total = 0
var px: Pixels
for p in px.mitems: p = Colour[float32](r: 0.3, g: 0.3, b: 0.3)
for f in 1 .. 256:
  o.settle(px, 0, Block, wire)
  total += wire[0].int
echo &"dim light: wanted {0.3*0.01*255:.4f} of 255, got {total/256:.4f}"
doAssert abs(total / 256 - 0.3 * 0.01 * 255) < 0.01
echo "all good, ", map.n, " lights"
