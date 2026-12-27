## Port of WLED's mode_pacifica (EUPL-1.2). State is explicit, so it runs and tests on a PC.
import fxmath
type Pacifica* = object
  ci*: array[4, uint32]

const
  frameTime = 23'u32
  pal1 = palette([0x002229'u32,0x001E2F,0x001934,0x001938,0x00143F,0x001443,0x00B047,0x00B04C,0x00004F,0x000054,0x000062,0x00006F,0x00007A,0x000085,0x47938A,0x64D08E])
  pal2 = palette([0x002229'u32,0x001E2F,0x001934,0x001938,0x00143F,0x001443,0x00B047,0x00B04C,0x00004F,0x000054,0x000062,0x00006F,0x00007A,0x000085,0x369B90,0x4FDC9B])
  pal3 = palette([0x00142C'u32,0x00193B,0x002247,0x002551,0x002C5A,0x002F63,0x00346B,0x003671,0x003B78,0x003F7F,0x00478E,0x004D9C,0x0054A9,0x005AB4,0x3F7FDC,0x5A9CFF])

func layer(i, intensity: uint32, p: Palette16, ciStart, waveScale, bri, offset: uint32): Rgb {.inline.} =
  let half = (waveScale shr 1) + 20
  let cs = scale16(sin16u(offset + (120 + intensity) * i), half) + half
  p.at(scale16(sin16u(ciStart + cs * i), 240), bri)

func render*(s: var Pacifica, px: var openArray[Rgb], realNow, speed, intensity: uint32) =
  let dt = (frameTime shr 2) + ((frameTime * speed) shr 7)
  let now = uint32(((realNow shr 2).uint64 + ((realNow.uint64 * speed) shr 7)) and 0xFFFFFFFF'u64)
  let d1 = dt * beatsin16(now, 3, 179, 269) div 256
  let d2 = dt * beatsin16(now, 4, 179, 269) div 256
  let d21 = (d1 + d2) div 2
  s.ci[0] = lo16(s.ci[0] + d1 * beatsin88(now, 1011, 10, 13))
  s.ci[1] = lo16(s.ci[1] - d21 * beatsin88(now, 777, 8, 11))
  s.ci[2] = lo16(s.ci[2] - d1 * beatsin88(now, 501, 5, 7))
  s.ci[3] = lo16(s.ci[3] - d2 * beatsin88(now, 257, 4, 6))
  let base = beatsin8(now, 9, 55, 65)
  var wave = beat8(now, 7)
  for n in 0 ..< px.len:
    let i = uint32(n)
    var c = Rgb(r: 2, g: 6, b: 10)
    c += layer(i, intensity, pal1, s.ci[0], beatsin16(now, 3, 11*256, 14*256), beatsin8(now, 10, 70, 130), 0'u32 - beat16(now, 301))
    c += layer(i, intensity, pal2, s.ci[1], beatsin16(now, 4, 6*256, 9*256), beatsin8(now, 17, 40, 80), beat16(now, 401))
    c += layer(i, intensity, pal3, s.ci[2], 6*256, beatsin8(now, 9, 10, 38), 0'u32 - beat16(now, 503))
    c += layer(i, intensity, pal3, s.ci[3], 5*256, beatsin8(now, 8, 10, 28), beat16(now, 601))
    let threshold = scale8(sin8(wave), 20) + base
    wave += 7
    let l = c.avg
    if l > threshold:
      let o = uint8(l - threshold)
      let o2 = qadd8(o, o)
      c += Rgb(r: o, g: o2, b: qadd8(o2, o2))
    px[n] = c
