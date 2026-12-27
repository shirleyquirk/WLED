## Fixed-point helpers. Unsigned arithmetic wraps in Nim; narrowing is explicit.
type
  Rgb* = object
    r*, g*, b*: uint8
  Palette16* = array[16, Rgb]

func rgb*(c: uint32): Rgb = Rgb(r: uint8(c shr 16 and 255), g: uint8(c shr 8 and 255), b: uint8(c and 255))
func palette*(c: array[16, uint32]): Palette16 =
  for i, v in c: result[i] = rgb(v)
template lo16*(x: uint32): uint32 = x and 0xFFFF'u32
func scale8*(i, s: uint32): uint32 {.inline.} = (i * (1 + s)) shr 8
func scale16*(i, s: uint32): uint32 {.inline.} = (i * (1 + s)) shr 16
func qadd8*(a, b: uint8): uint8 {.inline.} = uint8(min(uint32(a) + uint32(b), 255))
func `+=`*(a: var Rgb, b: Rgb) {.inline.} =
  a.r = qadd8(a.r, b.r); a.g = qadd8(a.g, b.g); a.b = qadd8(a.b, b.b)
func avg*(c: Rgb): uint32 {.inline.} = ((uint32(c.r) + c.g + c.b) * 21846) shr 16

func sin16u*(theta: uint32): uint32 {.inline.} =
  ## sin(theta) + 32768, theta taken modulo 65536
  let th = lo16(theta)
  var q = th and 0x7FFF
  if q > 0x4000: q = 0x8000'u32 - q
  let q2 = (q * q) shr 12
  var t = 5221'u32 - ((295 * q2) shr 16)
  t = 42332'u32 - ((t * q2) shr 16)
  t = 102939'u32 - ((t * q2) shr 16)
  let y = (q * t + 16384) shr 15
  if (th and 0x8000) != 0: 32768'u32 - y else: 32768'u32 + y

func sin8*(theta: uint32): uint32 {.inline.} =
  let x = theta and 0x7F
  let p = x * (128 - x)
  let v = p * (101749 + p * 7)
  (if (theta and 0x80) != 0: 0x20000000'u32 - v else: 0x20000000'u32 + v) shr 22 and 255

func beat88*(now, bpm88: uint32): uint32 {.inline.} = lo16((now * bpm88 * 280) shr 16)
func beat16*(now, bpm: uint32): uint32 {.inline.} = beat88(now, if bpm < 256: bpm shl 8 else: bpm)
func beat8*(now, bpm: uint32): uint32 {.inline.} = beat16(now, bpm) shr 8
func beatsin88*(now, bpm88, lo, hi: uint32): uint32 {.inline.} = lo + scale16(sin16u(beat88(now, bpm88)), hi - lo)
func beatsin16*(now, bpm, lo, hi: uint32): uint32 {.inline.} = lo + scale16(sin16u(beat16(now, bpm)), hi - lo)
func beatsin8*(now, bpm, lo, hi: uint32): uint32 {.inline.} = lo + scale8(sin8(beat8(now, bpm)), hi - lo)

func at*(p: Palette16, index, bri: uint32): Rgb {.inline.} =
  let hi = index shr 4 and 15
  let f2 = (index and 15) shl 4
  # Skip the blend when it lands exactly on an entry, as WLED does.
  var r = uint32(p[hi].r); var g = uint32(p[hi].g); var b = uint32(p[hi].b)
  if f2 != 0:
    let n = (hi + 1) and 15
    r = (r * (256 - f2) + uint32(p[n].r) * f2) shr 8
    g = (g * (256 - f2) + uint32(p[n].g) * f2) shr 8
    b = (b * (256 - f2) + uint32(p[n].b) * f2) shr 8
  Rgb(r: uint8((r * (bri + 1)) shr 8), g: uint8((g * (bri + 1)) shr 8), b: uint8((b * (bri + 1)) shr 8))
