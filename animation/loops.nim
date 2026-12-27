## Records effects as GIFs that stock WLED 16 plays with its Image effect: light n
## is pixel n. Uses Dreambox's own tape.nim; needs --path to its source folder:
##   nim c -r --path:../usermods/dreambox/source loops.nim
import std/[math, os, strformat]
import core, effects, show, tree, tape
let map = treeMap(readFile(treeFile))
proc record[E, K, S](name: string; e: E; knobs: array[K, Knob]; s: S; pal: Palette; seconds: int) =
  var p: Part[E, K, S]
  p.start(knobs)
  for i in 0 ..< 100: p.advance(40_000)
  var t: Tape
  for f in 0 ..< (seconds + 1) * 25:
    p.advance(40_000)
    let g = frame(p.effect, p.knobs, p.clock, p.state)
    var rgb = newSeq[uint8](2700)
    map.eachBlock(first, n):
      var px: Pixels
      g.shadeBlock(map, pal, first, n, px, 1)
      for i in 0 ..< n:
        let at = int(map.id[first + i]) * 3
        for c, v in [px[i].r, px[i].g, px[i].b]:
          rgb[at + c] = uint8(pow(unit(v).float, 1 / 2.2) * 255 + 0.5)      # WLED takes it from here
    t.add(rgb, f.float * 40)
  let kept = t.keep(30, 30, room = 400_000, seam = 25)     # the last second fades into the first
  createDir("gifs")
  writeFile("gifs" / name & ".gif", kept.file)
  echo &"{name}: {kept.file.len} bytes, {kept.seconds} s, {kept.loop.frames.len} frames"
const
  sea = palette([0x001030'u32, 0x0060a0, 0x20c0b0, 0x402080])
  warm = palette([0x200000'u32, 0xa01800, 0xff6000, 0xffd060])
  party = palette([0xff2050'u32, 0xffa000, 0x20d060, 0x2060ff, 0xa030ff])
record("sea", Sea(), seaKnobs, Nothing(), sea, 20)
record("comet", Comet(), cometKnobs, Nothing(), party, 20)
record("twinkle", Twinkle(), twinkleKnobs, Nothing(), party, 20)
record("ripples", Ripples(), rippleKnobs, Nothing(), party, 20)
record("aurora", Aurora(), auroraKnobs, Nothing(), sea, 20)
record("fire", Fire(), fireKnobs, FireState(), warm, 20)
