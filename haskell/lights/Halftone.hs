-- The preview's Halftone: a few big dots on top of dithering, and a mapping that moves by itself.
--
-- Right in Reference.hs, but the board can't run it yet: the dots need 47 places and 279 sums at every light, and
-- a program may have 32 places. That's what ready-compiled blocks are for. So it isn't in `effects`, and `make check`
-- doesn't cover it. `make halftone` draws it.
module Halftone where

import Data.Function ((&))
import Pattern
import Signal
import Light
import Effects

-- A canvas has cells once something draws on it. `centre` is the middle of the cell a point falls in.
centre :: Int -> Point -> Point
centre n (Point u v) = Point (snap u) (snap v)
  where k = fromIntegral n
        snap a = (whole ((a + 1) / 2 * k) + 0.5) / k * 2 - 1

-- The cells near a point: a kernel that sits on the grid, instead of on the point.
near :: Int -> Point -> [Point]
near n at = [ shift (fromInteger i * step) (fromInteger j * step) (centre n at) | j <- [-1 .. 1], i <- [-1 .. 1] ]
  where step = 2 / fromIntegral n

-- Fewer shades. Which way a cell rounds depends on where it is: ordered dithering, 4 by 4.
crush :: Int -> Signal -> Picture -> Picture
crush n shades p at = Light (go red) (go green) (go blue) (cover c)
  where
    c = p at
    Point u v = centre n at
    x = whole ((u + 1) / 2 * fromIntegral n); y = whole ((v + 1) / 2 * fromIntegral n)
    bit k a = whole (part (a / (2 * k)) * 2)
    odd' a b = a + b - 2 * a * b
    nudge = (8 * odd' (bit 1 x) (bit 1 y) + 4 * bit 1 y + 2 * odd' (bit 2 x) (bit 2 y) + bit 2 y + 0.5) / 16
    go ch = clamp 0 1 $ whole (ch c * (shades - 1) + nudge) / (shades - 1)

-- Each cell becomes a round dot, as wide as `width` says for its own colour. Dots overlap.
spots :: Int -> (Light -> Signal) -> Picture -> Picture
spots n width p at@(Point u v) = foldr1 lighten [ dot' c (p c) | c <- near n at ]
  where
    dot' (Point a b) colour = dim fade colour
      where away = root ((u - a) * (u - a) + (v - b) * (v - b)) * fromIntegral n / 2
            fade = clamp 0 1 ((width colour - away) / 0.3)

bright :: Light -> Signal
bright c = brightest [red c, green c, blue c]

-- Look at a picture through a mapping.
through :: (Point -> Point) -> Picture -> Picture
through mapping p = p . mapping

size :: Signal
size = knob "size" 1.1 (0.3, 1.5)

halftone :: Layer
halftone = ripples
         & crush 12 4
         & drawn 12
         & spots 12 (\c -> size * (0.3 + 0.7 * bright c))
         & through (spin (time / 20) . zoom 1.1)             -- the mapping: moves, whatever the picture does
         & fromAbove
