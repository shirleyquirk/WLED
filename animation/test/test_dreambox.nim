## Shows that Dreambox's engine is a step and a shade too. Its colours here are the
## same bytes that its own frames.nim writes. Args: a .drm file
import std/os
import core, show, packets
import stage as dreambox
type
  Dream = object
  DreamKnob = enum Dreaming
  DreamFrame = object
    s: ptr Stage
    fade: int
proc none(at: int; into: var Bytes): int = 0
proc step(e: Dream; s: var Stage; k: array[DreamKnob, float32]) = s.step(int(k[Dreaming] * 255), none)
func frame(e: Dream; k: array[DreamKnob, float32]; clock: Clock; s: var Stage): DreamFrame =
  DreamFrame(s: addr s, fade: int((clock.us mod 40_000) * 255 div 40_000))
func shade(f: DreamFrame; l: Light[float32]; pal: Palette): Colour[float32] =
  let c = f.s[].colour(int(l.id), f.fade)
  Colour[float32](r: float32(c[0]), g: float32(c[1]), b: float32(c[2]))
var file: Bytes
for c in readFile(paramStr(1)): file.add uint8(c)
var
  p: Part[Dream, DreamKnob, Stage]
  own = Stage(file: file)
  map = LightMap(n: 900)
p.start([Dreaming: knob(0, 1, 1)])
p.state.file = file
doAssert p.state.open(4321, 0, none) and own.open(4321, 0, none)
for i in 0 ..< 900: map.id[i] = float32(i)
for t in 1 .. 100:
  p.advance(40_000)
  own.step(255, none)
  let f = frame(p.effect, p.knobs, p.clock, p.state)
  map.eachBlock(first, n):
    var px: Pixels
    f.shadeBlock(map, default(Palette), first, n, px, 1)
    for i in 0 ..< n:
      let c = own.colour(first + i, 0)
      doAssert (px[i].r, px[i].g, px[i].b) == (float32(c[0]), float32(c[1]), float32(c[2]))
echo "Dreambox runs in the framework, 100 frames the same"
