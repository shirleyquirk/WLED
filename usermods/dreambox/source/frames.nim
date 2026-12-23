## Writes what the stage shows, for checking other builds of it against:
##   nim c -r -d:float32only frames.nim dream.drm clip.gif out.frames
## 300 frames, the slider going from watching to dreaming, luck 4321.
import std/os
import packets, stage

proc bytes(name: string): Bytes =
  if fileExists(name):
    for c in readFile(name): result.add uint8(c)

let clip = bytes(paramStr(2))
proc fetch(at: int; into: var Bytes): int =
  result = clamp(clip.len - at, 0, into.len)
  for i in 0 ..< result: into[i] = clip[at + i]

var
  s = Stage(file: bytes(paramStr(1)))
  shown = ""
doAssert s.open(4321, clip.len, fetch)
for t in 0 ..< 300:
  s.step(min(255, t), fetch)
  for i in 0 ..< s.lights:
    for v in s.colour(i, t and 255): shown.add char(v)
writeFile(paramStr(3), shown)
echo s.lights, " lights, clip: ", s.hasClip
