{-# LANGUAGE DuplicateRecordFields, OverloadedRecordDot #-}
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
  , ("hill", hill), ("snake", snake), ("sweep", sweep), ("runner", runner), ("rings", rings), ("glass", glass), ("curves", curves), ("holes", holes)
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

-- | A curve.
hill :: Patch Lights
hill = do
  curve  <- figure { region = Stroke { width = 0.1, path = arch }, colour = Colour 1 0.4 0 1 }
  lights <- place
  look lights curve

-- | A curve with two bends, that sways.
snake :: Patch Lights
snake = do
  curve  <- figure { region = Stroke { width = 0.1, path = Bezier [Point (-0.8) 0, Point (-0.2) (1.5 * sway), Point 0.2 (-1.5 * sway), Point 0.8 0] }
                   , colour = Colour 0.2 1 0.4 1 }
  lights <- place
  look lights curve
  where sway = wave (time / 6)

-- | A quarter of an ellipse, going round.
sweep :: Patch Lights
sweep = do
  arc    <- figure { region = Stroke { width = 0.15, path = Trim { start = turn, end = turn + 0.25, path = Ellipse { middle = Point 0 0, across = 1.5, up = 0.9 } } }
                   , colour = Colour 0.1 0.6 1 1
                   , feather = 0.05 }
  lights <- place
  look lights arc
  where turn = time / 4

-- | A light running back and forth along a curve.
runner :: Patch Lights
runner = do
  light  <- figure { region = Stroke { width = 0.1, path = Trim { start = spot - 0.1, end = spot + 0.1, path = arch } }
                   , colour = Colour 1 0.4 0 1 }
  lights <- place
  look lights light
  where spot = 0.5 + 0.4 * wave (time / 8)

arch :: Path
arch = Bezier [Point (-0.7) (-0.6), Point 0 1.2, Point 0.7 (-0.6)]

-- | A ring for each cell, with soft edges.
rings :: Patch Lights
rings = do
  canvas <- cells { wide = 4, high = 4 }
  let p = canvas.position
  shape  <- figure { region = Stroke { width = 0.06, path = Ellipse { middle = p, across = 0.3, up = 0.3 } }
                   , colour = palette sunset (0.5 + 0.5 * p.y)
                   , feather = 0.03 }
  lights <- place
  look lights shape

-- | A wide see-through curve over a disc.
glass :: Patch Lights
glass = do
  curve  <- figure { region = Stroke { width = 0.3, path = arch }, colour = Colour 0 0.4 1 0.5, feather = 0.05 }
  disc   <- figure { region = Filled { path = Ellipse { middle = Point 0 0, across = 1, up = 1 } }, colour = Colour 1 0.3 0 1 }
  lights <- place
  front  <- look lights curve
  back   <- look lights disc
  front `over` back

-- | A small curve for each cell.
curves :: Patch Lights
curves = do
  canvas <- cells { wide = 3, high = 3 }
  let p = canvas.position
      shift x y = Point (p.x + x) (p.y + y)
  shape  <- figure { region = Stroke { width = 0.08, path = Bezier [shift (-0.2) (-0.1), shift 0 0.4, shift 0.2 (-0.1)] }
                   , colour = palette sunset (0.5 + 0.5 * p.y) }
  lights <- place
  look lights shape

-- | A box with a hole that moves, coloured from left to right.
holes :: Patch Lights
holes = do
  shape  <- painted { region = Cut Box { middle = Point 0 0, across = 1.4, up = 0.7 }
                                   Filled { path = Ellipse { middle = Point (0.4 * wave (time / 4)) 0, across = 0.5, up = 0.5 } }
                    , paint = \p -> palette sunset (0.5 + 0.5 * p.x) }
  lights <- place
  look lights shape
