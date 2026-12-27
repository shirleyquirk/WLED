## The first tree's lights, read from its survey when this is compiled.
import std/[json, math, os]
import core
const treeFile* = currentSourcePath() /../ "../usermods/dreambox/source/trees/first/tree-layout.json"
proc treeMap*(text: string): LightMap =
  let j = parseJson(text)
  let high = j["high"].getFloat
  for l in j["lights"]:
    if not l["on"].getBool: continue
    let
      (x, y, z) = (l["x"].getFloat / high, l["y"].getFloat / high, l["z"].getFloat / high)
      i = result.n
    result.x[i] = x.float32
    result.y[i] = y.float32
    result.z[i] = z.float32
    result.radius[i] = hypot(x, z).float32
    let turn = arctan2(x, z) / (2 * PI)
    result.turn[i] = float32(turn - math.floor(turn))
    result.id[i] = float32(l["light"].getInt)
    inc result.n
proc palette*(stops: openArray[uint32]): Palette =
  ## Given as sRGB, blended and kept as linear light. Goes round.
  func linear(c: uint32; shift: int): float =
    let v = float((c shr shift) and 255) / 255
    if v <= 0.04045: v / 12.92 else: pow((v + 0.055) / 1.055, 2.4)
  for i in 0 .. 255:
    let
      at = i.float * stops.len.float / 256
      (a, b) = (stops[at.int], stops[(at.int + 1) mod stops.len])
      t = at - math.floor(at)
    template one(s: int): float32 = float32(linear(a, s) * (1 - t) + linear(b, s) * t)
    result[i] = Colour[float32](r: one(16), g: one(8), b: one(0))
