{-# LANGUAGE OverloadedRecordDot #-}
-- | The examples in the guide to writing patches. `make picture of=oneDot` draws one.
module Guide (guide) where

import Prelude hiding (tail)

import Patch
import Patches (average, ball, flowers, spots, sunset)

guide :: [(String, Patch Lights)]
guide =
  [ ("mine", mine)
  , ("oneDot", oneDot), ("sway", sway), ("twoDots", twoDots), ("manyDots", manyDots), ("spin", spin)
  , ("ring", ring), ("blurred", blurred), ("comet", comet)
  , ("curve", curve), ("rings", rings), ("gauge", gauge), ("beads", beads)
  , ("spots", spots), ("ball", ball), ("flowers", flowers) ]

-- | Yours to change.
mine :: Patch Lights
mine = oneDot

oneDot :: Patch Lights
oneDot = do
  dot    <- circle { size = 0.5, colour = Colour 1 0.4 0 1 }
  lights <- place
  look lights dot

sway :: Patch Lights
sway = do
  dot    <- circle { at = Point (0.6 * wave (time / 4)) 0
                   , size = width
                   , colour = Colour 1 0.4 0 1 }
  lights <- place
  look lights dot
  where width = knob "width" 0.4 (0.1, 1)

twoDots :: Patch Lights
twoDots = do
  red    <- circle { at = Point (0.4 * wave (time / 4)) 0, size = 0.5, colour = Colour 1 0 0.1 1 }
  blue   <- circle { size = 0.7, colour = Colour 0 0.2 1 1 }
  lights <- place
  front  <- look lights red
  back   <- look lights blue
  front `over` back

manyDots :: Patch Lights
manyDots = do
  canvas  <- cells { wide = 6, high = 6 }
  let p = canvas.position
  dots    <- circle { at = p
                    , size = 0.1 + 0.08 * wave (p.x + time / 3)
                    , colour = palette sunset (0.5 + 0.5 * p.y) }
  lights  <- place
  look lights dots

spin :: Patch Lights
spin = do
  canvas  <- cells { wide = 6, high = 6 }
  let p = canvas.position
  dots    <- circle { at = p, size = 0.16, colour = palette sunset (0.5 + 0.5 * p.y) }
  lights  <- place
  look (turned (time / 10) lights) dots

ring :: Patch Lights
ring = do
  shape   <- stamp { size = 0.8
                   , paint = \p -> Colour 0.1 1 0.5 1 `fading` edge (abs (away p - 0.6) / 0.35) }
  lights  <- place
  look lights shape

blurred :: Patch Lights
blurred = do
  canvas  <- cells { wide = 16, high = 16 }
  let p = canvas.position
  stripes <- fill { grid = canvas, colour = palette sunset (quantise 2 (0.5 + 0.5 * wave (p.x + time / 6))) }
  soft    <- nearby { grid = stripes, reach = 2, mix = average }
  lights  <- place
  look lights soft

comet :: Patch Lights
comet = do
  dot    <- circle { at = Point (0.6 * wave (time / 3)) (0.6 * wave (time / 3 + 0.25))
                   , size = 0.15
                   , colour = Colour 0.2 0.5 1 1 }
  now    <- draw { shape = dot, wide = 32, high = 32 }
  tail   <- loop 32 32 $ \before -> do
    faded <- dim 0.96 before
    lighten now faded
  lights <- place
  look lights tail

-- | A light running along a bezier.
curve :: Patch Lights
curve = do
  line   <- figure { outline = Stroke { width = 0.16, path = Bezier { from = Point (-0.7) (-0.6), bend = Point (wave (time / 4)) 1.2, to = Point 0.7 (-0.6) } }
                   , ink = \spot -> palette sunset (0.5 + 0.5 * wave (spot.along - time / 2)) }
  lights <- place
  look lights line

-- | A ring for each cell.
rings :: Patch Lights
rings = do
  canvas <- cells { wide = 4, high = 4 }
  let p = canvas.position
  shape  <- figure { outline = Stroke { width = 0.06, path = Disc { middle = p, radius = 0.15 + 0.06 * wave (p.x + time / 3) } }
                   , ink = \_ -> palette sunset (0.5 + 0.5 * p.y) }
  lights <- place
  look lights shape

-- | A box with a hole in it.
gauge :: Patch Lights
gauge = do
  shape  <- figure { outline = Cut (Box { middle = Point 0 0, across = 1.4, up = 0.7 }) (Disc { middle = Point (0.4 * wave (time / 4)) 0, radius = 0.25 })
                   , ink = \spot -> palette sunset (0.5 + 0.5 * spot.point.x) }
  lights <- place
  look lights shape

-- | The same curve as a row of 32 dots, with no outlines.
beads :: Patch Lights
beads = do
  row    <- cells { wide = 32, high = 1 }
  let t = 0.5 + 0.5 * row.position.x
      on a b c = a * (1 - t) * (1 - t) + b * 2 * t * (1 - t) + c * t * t
  dots   <- circle { at = Point (on (-0.7) (wave (time / 4)) 0.7) (on (-0.6) 1.2 (-0.6))
                   , size = 0.1
                   , colour = palette sunset (0.5 + 0.5 * wave (t - time / 2)) }
  lights <- place
  look lights dots
