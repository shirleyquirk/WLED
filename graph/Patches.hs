{-# LANGUAGE OverloadedRecordDot #-}
-- | Patches to test the language on.
module Patches where

import Patch

-- | A circle for every cell of a small dithered picture. Where it is comes from the cell, how wide from how
-- bright the cell is, and its colour from a palette.
spots :: Patch Lights
spots = do
  canvas  <- cells { wide = 12, high = 12 }
  picture <- fill { grid = canvas, colour = grey (clouds canvas.position) }
  coarse  <- diffuse { grid = picture, levels = 4 }
  dots    <- circle { at = coarse.position
                    , size = spread * (0.3 + coarse.bright)
                    , colour = palette sunset coarse.bright
                    , overlap = Brightest }
  lights  <- place
  look (turned (time / 20) lights) dots
  where
    spread = knob "spread" 0.1 (0.02, 0.3)
    clouds p = 0.5 + 0.25 * wave (0.6 * p.x + time / 7) + 0.25 * wave (0.5 * p.y - 0.4 * p.x - time / 9)

-- | One circle on a Lissajous path. It goes two ways: straight to the lights, and through a trail, like reverb.
ball :: Patch Lights
ball = do
  dot    <- circle { at = Point (0.7 * wave (time * 3 / 8))
                                (0.7 * wave (time * 2 / 8 + 0.25))
                   , size = 0.2
                   , colour = palette sunset 0.9 }
  echo   <- trail { shape = dot, feedback = fade, wide = 24, high = 24 }
  lights <- place
  dry    <- look lights dot
  wet    <- look lights echo
  dry `over` wet
  where fade = knob "fade" 0.93 (0, 0.99)

sunset :: [(Double, Double, Double)]
sunset = [(0.1, 0, 0.3), (0.7, 0, 0.3), (1, 0.35, 0), (1, 0.8, 0.3)]

-- | A circle for each cell of a picture this many cells across, some overlapping. `spread` 1 just touches the next.
dots :: Int -> Patch Lights
dots n = do
  canvas  <- cells n n
  let p = canvas.position
  picture <- fill canvas (Colour (part p.x) (part (p.y + 0.3)) (part (0.6 - p.x * p.y)) 1)
  circles <- circle { at = picture.position
                    , size = spread * (0.4 + 0.6 * picture.bright) / fromIntegral n
                    , colour = picture.colour }
  lights  <- place
  look lights circles
  where
    spread = knob "spread" 1 (0.5, 5)
    part a = 0.5 + 0.5 * wave (time / 5 + a)

-- | Not a circle: a flower for each cell, from a blurred picture. Neither function can look further than it says.
flowers :: Patch Lights
flowers = do
  canvas  <- cells { wide = 12, high = 12 }
  let p = canvas.position
  picture <- fill { grid = canvas
                  , colour = Colour (0.5 + 0.5 * wave (p.x + time / 5)) (0.5 + 0.5 * wave (p.y - time / 7)) 0.4 1 }
  soft    <- nearby { grid = picture, reach = 1, mix = average }
  petals  <- stamp { at = soft.position
                   , size = 0.25 * soft.bright
                   , paint = \q -> soft.colour `fading` clamp 0 1 (4 * (0.6 + 0.4 * wave (2 * q.x * q.y) - away q)) }
  lights  <- place
  look lights petals

-- | The colour halfway between all of these.
average :: [Colour] -> Colour
average cs = Colour (mean [ c.red | c <- cs ]) (mean [ c.green | c <- cs ]) (mean [ c.blue | c <- cs ]) 1
  where mean ns = sum ns / fromIntegral (length ns)
