## Checks player.nim against the reference: the same colours for every patch in Guide.hs, and the same bytes refused.
## `make player` writes the files it reads, and runs it.
import std/[os, strutils, strformat, algorithm]
import player

let here = currentSourcePath().parentDir / "build"
var x, y: seq[float32]
for line in lines(here / "lights.txt"):
  let parts = line.splitWhitespace
  x.add float32(parts[0].parseFloat)
  y.add float32(parts[1].parseFloat)

proc bytesOf(s: string): seq[byte] = cast[seq[byte]](s)

var failed = false
proc check(ok: bool; what: string) =
  if not ok:
    echo "WRONG: ", what
    failed = true

# The same colours.
var names: seq[string]
for path in walkFiles(here / "*.patch"): names.add path.splitFile.name
sort names
check names.len > 0, "no patches to try"
echo "patch     memory  furthest off, of 255   lights more than 0.5 off"
for name in names:
  let
    data = readFile(here / name & ".patch").bytesOf
    right = readFile(here / name & ".colours")
    ticks = right.len div (16 * x.len)
  var p: Player
  let refusal = p.load(data, x, y, 1_000_000)
  check refusal.why == "", &"{name} is refused, step {refusal.step}: {refusal.why}"
  if refusal.why != "": continue
  var furthest = 0.0
  var off = 0
  for t in 0 ..< ticks:
    p.frame(3_000_000 + 40_000 * t)
    for i, c in p.colours:
      var most = 0.0
      for k, v in [c.r, c.g, c.b, c.a]:
        var want: float32
        copyMem(addr want, addr right[16 * (t * x.len + i) + 4 * k], 4)
        most = max(most, 255 * abs(float(v) - float(want)))
      furthest = max(furthest, most)
      if most > 0.5: inc off
  echo alignLeft(name, 10), alignLeft($p.bytes, 8), formatFloat(furthest, ffDecimal, 4), "   ", off, " of ", ticks * x.len
  check off == 0, name

  # The same trail, whether frames land on the ticks, between them, or miss some out.
  var often, seldom: Player
  discard often.load(data, x, y, 1_000_000)
  discard seldom.load(data, x, y, 1_000_000)
  for f in 0 .. 60: often.frame(3_000_000 + 40_000 * f div 6)
  seldom.frame(3_000_000)
  seldom.frame(3_000_000 + 400_000)
  check often.colours == seldom.colours, name & " depends on the frame rate"

# The same bytes refused, and nothing accepted that can't be played.
let damaged = readFile(here / "damaged").bytesOf
var at, accepted, refused = 0
while at < damaged.len:
  let count = int(damaged[at + 1]) or int(damaged[at + 2]) shl 8
  let fine = damaged[at] == 1
  let data = damaged[at + 3 ..< at + 3 + count]
  var p: Player
  let refusal = p.load(data, x[0 ..< 20], y[0 ..< 20], 100_000_000)
  if (refusal.why == "") != fine:
    check false, &"damaged file at {at}: the reference says {fine}, step {refusal.step}: {refusal.why}"
  if refusal.why == "":
    inc accepted
    for us in [3_000_000, 3_040_000, 3_110_000]: p.frame(us)
  else: inc refused
  at += 3 + count
echo refused, " damaged files refused, ", accepted, " played"

# Not enough memory is a refusal, and leaves the old patch playing.
var p: Player
discard p.load(readFile(here / "ball.patch").bytesOf, x, y, 1_000_000)
p.frame(0)
let old = p.colours
check p.load(readFile(here / "spots.patch").bytesOf, x, y, 1000).why != "", "a patch too big for its room is accepted"
p.frame(0)
check p.colours == old, "a refused patch changed the old one"
if failed: quit 1
