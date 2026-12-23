## Temper colours, from the physics. Heat polished steel and it grows a skin of
## oxide a few tens of nanometres thick. Light bouncing off the top of the skin
## interferes with light bouncing off the steel beneath, so thickness alone
## picks the colour: straw, bronze, purple, blue.
import std/[complex, math]

const
  Oxide = complex(2.4, 0.1)       # refractive indices, near enough constant
  Steel = complex(2.85, 3.05)     # across the visible range
  Thick = 46.0                    # nm: deep blue
  Thin = 12.0                     # nm: pale straw
  Stops = 32

func reflected(nm, wavelength: float): float =
  let
    top = (1.0 - Oxide) / (1.0 + Oxide)
    bottom = (Oxide - Steel) / (Oxide + Steel)
    delay = exp(complex(0.0, 4 * PI * nm / wavelength) * Oxide)
  abs2((top + bottom * delay) / (1.0 + top * bottom * delay))

func bell(x, mid, left, right: float): float =
  exp(-0.5 * ((x - mid) / (if x < mid: left else: right)) ^ 2)

func film*(nm: float): array[3, float] =
  ## Linear sRGB of white light off a film this thick. The bells are Wyman,
  ## Sloan and Shirley's fit to how the eye weighs each wavelength (CIE 1931).
  var xyz, white: array[3, float]
  for step in 0 .. 30:
    let
      w = 400 + 10 * step.float
      r = reflected(nm, w)
      eye = [1.056 * bell(w, 599.8, 37.9, 31.0) + 0.362 * bell(w, 442.0, 16.0, 26.7) -
               0.065 * bell(w, 501.1, 20.4, 26.2),
             0.821 * bell(w, 568.8, 46.9, 40.5) + 0.286 * bell(w, 530.9, 16.3, 31.1),
             1.217 * bell(w, 437.0, 11.8, 36.0) + 0.681 * bell(w, 459.0, 26.0, 13.8)]
    for i in 0 .. 2:
      xyz[i] += eye[i] * r
      white[i] += eye[i]
  let
    x = xyz[0] / white[0] * 0.9505
    y = xyz[1] / white[1]
    z = xyz[2] / white[2] * 1.089
  [max(0.0, 3.2406 * x - 1.5372 * y - 0.4986 * z),
   max(0.0, -0.9689 * x + 1.8758 * y + 0.0415 * z),
   max(0.0, 0.0557 * x - 0.2040 * y + 1.0570 * z)]

func films(): array[Stops + 1, array[3, float]] =
  for i in 0 .. Stops: result[i] = film(Thick + (Thin - Thick) * i.float / Stops)

const table = films()             # worked out by the compiler

func temper*(t: float): array[3, float] =
  ## t = 0 is deep blue, t = 1 pale straw: dark to light, as on the steel.
  let
    x = clamp(t, 0.0, 1.0) * Stops
    i = min(Stops - 1, int(x))
  for c in 0 .. 2: result[c] = table[i][c] + (table[i + 1][c] - table[i][c]) * (x - i.float)
