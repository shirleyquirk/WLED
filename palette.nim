## Palettes. A palette is a curve through colour space, climbing from dark to
## light, and the N colours are points on it.
##
##   Which curve?   Chance: a hue, a turn and a strength. Every roll is usable.
##   Which points?  Geometry. Dithering mixes light in straight lines, so the
##                  best N points are the corners of the N-1 straight lines
##                  that stay closest to the curve.
##
## There are four kinds of curve, all climbing through the same lightness.
import std/math
import dreambox, temper

type
  Rgb* = array[3, float]          # linear light, 0..1
  Path* = enum
    Smooth = "smooth"             # OKLab: strength swells and fades smoothly
    OkEdge = "okedge"             # OKLab: strength is a share of what the screen can show
    HsLuv = "hsluv"               # the same idea in CIELUV, which is what HSLuv is
    Temper = "temper"             # oxide on steel: only strength applies
  Palette* = object
    path*: Path
    hue*, turn*: float            # degrees: where it starts, how far it swings
    chroma*: float                # strength, about 0..0.3
  Inks* = object
    n*: int
    at*: array[MaxLevels, float]  # where on the curve, 0..1
    rgb*: array[MaxLevels, Rgb]

const
  Steps = 32                      # how finely the curve is searched
  MaxChroma* = 0.26               # full strength
  Golden = 137.50776              # degrees: no two palettes in a row look alike

func toLab(c: Rgb): array[3, float] =
  let
    l = cbrt(0.4122214708 * c[0] + 0.5363325363 * c[1] + 0.0514459929 * c[2])
    m = cbrt(0.2119034982 * c[0] + 0.6806995451 * c[1] + 0.1073969566 * c[2])
    s = cbrt(0.0883024619 * c[0] + 0.2817188376 * c[1] + 0.6299787005 * c[2])
  [0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
   1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
   0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s]

func oklch(light, chroma, hue: float): Rgb =
  let
    (a, b) = (chroma * cos(degToRad(hue)), chroma * sin(degToRad(hue)))
    l = (light + 0.3963377774 * a + 0.2158037573 * b) ^ 3
    m = (light - 0.1055613458 * a - 0.0638541728 * b) ^ 3
    s = (light - 0.0894841775 * a - 1.2914855480 * b) ^ 3
  [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
   -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
   -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s]

func lchuv(light, chroma, hue: float): Rgb =
  let
    L = 100 * light
    u = chroma * cos(degToRad(hue)) / (13 * L) + 0.19783
    v = chroma * sin(degToRad(hue)) / (13 * L) + 0.46832
  if v <= 0.001: return [-1.0, -1, -1]           # no such colour
  let
    y = if L > 8: ((L + 16) / 116) ^ 3 else: L / 903.3
    x = y * 9 * u / (4 * v)
    z = y * (12 - 3 * u - 20 * v) / (4 * v)
  [3.2409699419 * x - 1.5373831776 * y - 0.4986107603 * z,
   -0.9692436363 * x + 1.8759675015 * y + 0.0415550574 * z,
   0.0556300797 * x - 0.2039769589 * y + 1.0569715142 * z]

func fits(c: Rgb): bool =
  for v in c:
    if v < -0.0001 or v > 1.0001: return false
  true

func luminance(c: Rgb): float = 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]

type Space = proc (light, chroma, hue: float): Rgb {.noSideEffect, nimcall.}

func strongest(space: Space; light, hue, limit: float): float =
  ## The most chroma, up to `limit`, that a screen can show here.
  if space(light, limit, hue).fits: return limit
  var hi = limit
  for _ in 1 .. 16:
    let mid = (result + hi) / 2
    if space(light, mid, hue).fits: result = mid else: hi = mid

func colour*(p: Palette; t: float): Rgb =
  ## The curve, from t = 0 (dark) to t = 1 (light).
  let
    light = 0.08 + 0.87 * t                      # always climbing
    hue = p.hue + p.turn * t                     # turning as it goes
    strength = p.chroma / MaxChroma
    swell = pow(sin(PI * (0.07 + 0.86 * t)), 0.8) # strongest midway
  result = case p.path
    of Smooth: oklch(light, strongest(oklch, light, hue, p.chroma * swell), hue)
    of OkEdge: oklch(light, strength * strongest(oklch, light, hue, 0.4), hue)
    of HsLuv: lchuv(light, strength * strongest(lchuv, light, hue, 200), hue)
    of Temper:
      let
        steel = temper(t).toLab                  # its hue and chroma, our lightness
        h = radToDeg(arctan2(steel[2], steel[1]))
        c = hypot(steel[1], steel[2]) * strength * 2
      oklch(light, strongest(oklch, light, h, c), h)
  for v in result.mitems: v = clamp(v, 0.0, 1.0)

func mixFor(a, b, c: Rgb): float =
  ## How much of `b` to mix into `a` to match the brightness of `c`.
  let span = b.luminance - a.luminance
  if span <= 0: 0.0 else: clamp((c.luminance - a.luminance) / span, 0.0, 1.0)

func stray(curve: openArray[Rgb]; i, j: int): float =
  ## The furthest a dithered mix of points i and j gets from the curve.
  for k in i + 1 ..< j:
    let s = mixFor(curve[i], curve[j], curve[k])
    var mix: Rgb
    for c in 0 .. 2: mix[c] = curve[i][c] + s * (curve[j][c] - curve[i][c])
    let (p, q) = (mix.toLab, curve[k].toLab)
    result = max(result, sqrt((p[0] - q[0]) ^ 2 + (p[1] - q[1]) ^ 2 + (p[2] - q[2]) ^ 2))

func inks*(p: Palette; n: int; top = 1.0): Inks =
  ## The n colours whose mixes stay closest to the curve between 0 and `top`.
  ## A shortest-path search: best[k][j] is the smallest worst-case stray that
  ## reaches step j with k lines, and came[k][j] is the step before it.
  var curve: array[Steps + 1, Rgb]
  for i in 0 .. Steps: curve[i] = p.colour(top * i.float / Steps)
  var
    best: array[MaxLevels, array[Steps + 1, float]]
    came: array[MaxLevels, array[Steps + 1, int]]
  for i in 1 .. Steps: best[0][i] = Inf
  for k in 1 ..< n:
    for j in 0 .. Steps: best[k][j] = Inf
  for i in 0 ..< Steps:
    for j in i + 1 .. Steps:
      let s = curve.stray(i, j)
      for k in 1 ..< n:
        let worst = max(best[k - 1][i], s)
        if worst < best[k][j]:
          best[k][j] = worst
          came[k][j] = i
  result.n = n
  var i = Steps
  for k in countdown(n - 1, 0):
    result.at[k] = top * i.float / Steps
    result.rgb[k] = curve[i]
    i = came[k][i]

func blend*(inks: Inks; p: Palette; t: float): float =
  ## Brightness t as a position 0..1 along the inks, ready for dither():
  ## halfway between inks 1 and 2 means half the dots of each.
  let c = p.colour(t)
  var k = 0
  while k < inks.n - 2 and t > inks.at[k + 1]: inc k
  (k.float + mixFor(inks.rgb[k], inks.rgb[k + 1], c)) / float(inks.n - 1)

func encode*(c: Rgb): Rgb =
  ## Linear light to sRGB 0..255. An LED panel wants the linear one.
  for i in 0 .. 2:
    let v = c[i]
    result[i] = 255 * (if v <= 0.0031308: 12.92 * v else: 1.055 * pow(v, 1 / 2.4) - 0.055)

func another*(p: Palette; d: var Dice): Palette =
  ## Chance picks the curve, stepping the hue by the golden angle.
  let
    size = 40 + d.roll * 220
    way = if d.roll < 0.5: -1.0 else: 1.0
  Palette(path: p.path, hue: (p.hue + Golden) mod 360, turn: size * way, chroma: 0.10 + d.roll * 0.16)
