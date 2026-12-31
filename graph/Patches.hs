-- | Two patches to test the graph on.
module Patches where

import Graph

-- | A circle for every cell of a small dithered picture. Where it is comes from the cell, how wide from how
-- bright the cell is, and its colour from a palette.
spots :: Patch Lights
spots = do
  canvas  <- cells 12 12
  picture <- fill canvas (grey (clouds (position canvas)))
  coarse  <- diffuse 4 picture
  dots    <- circle Brightest (position coarse) (size * (0.3 + bright coarse)) (palette sunset (bright coarse))
  lights  <- place
  look (turned (time / 20) lights) dots
  where
    size = knob "size" 0.1 (0.02, 0.3)
    grey v = Colour v v v 1
    clouds (Point x y) = 0.5 + 0.25 * wave (0.6 * x + time / 7) + 0.25 * wave (0.5 * y - 0.4 * x - time / 9)

-- | One circle on a Lissajous path. It goes two ways: straight to the lights, and through a trail, like reverb.
ball :: Patch Lights
ball = do
  dot    <- circle Brightest (Point (0.7 * wave (time * 3 / 8)) (0.7 * wave (time * 2 / 8 + 0.25))) 0.2 (palette sunset 0.9)
  echo   <- trail fade 24 24 dot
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
  let Point x y = position canvas
  picture <- fill canvas (Colour (part x) (part (y + 0.3)) (part (0.6 - x * y)) 1)
  circles <- circle OnTop (position picture) (spread * (0.4 + 0.6 * bright picture) / fromIntegral n) (colour picture)
  lights  <- place
  look lights circles
  where
    spread = knob "spread" 1 (0.5, 5)
    part a = 0.5 + 0.5 * wave (time / 5 + a)

-- | Not a circle: a flower for each cell, from a blurred picture. Neither function can look further than it says.
flowers :: Patch Lights
flowers = do
  canvas  <- cells 12 12
  let Point x y = position canvas
  picture <- fill canvas (Colour (0.5 + 0.5 * wave (x + time / 5)) (0.5 + 0.5 * wave (y - time / 7)) 0.4 1)
  soft    <- nearby 1 picture average
  petals  <- stamp OnTop (position soft) (0.25 * bright soft) $ \p@(Point u v) ->
               colour soft `fading` clamp 0 1 (4 * (0.6 + 0.4 * wave (2 * u * v) - away p))
  lights  <- place
  look lights petals
  where average cs = Colour (mean red cs) (mean green cs) (mean blue cs) 1
        mean part cs = sum (map part cs) / fromIntegral (length cs)
