-- What it is like to write one.
module Effects where

import Pattern
import Signal
import Light

ocean, ember, flame :: [Light]
ocean = [rgb 0 0 0.1, rgb 0 0.3 0.6, rgb 0.6 1 0.9]
ember = [rgb 0.2 0 0, rgb 1 0.3 0, rgb 1 0.9 0.5]
flame = [glow (rgb 0 0 0) 0, rgb 0.8 0.1 0, rgb 1 0.5 0, rgb 1 0.9 0.5]

ring :: Env
ring = Env { attack = 0.03, decay = 0.1, sustain = 0.6
           , release = knob "release" 0.5 (0.05, 1.5) }

grey :: Signal -> Light
grey a = rgb a a a

-- Straight on the lights: a rhythm that climbs, as each height hears it a little later.
climb :: Layer
climb at = palette ember . delay (height at) . play ring $ euclid 3 8

-- A picture with a loop in it.
ripples :: Picture
ripples (Point u v) = palette ocean . named "water" $ 0.5 + 0.1 * sum [ ripple (fromInteger i) | i <- [1 .. 5] ]
  where
    ripple i = wave (4 * away (0.4 * wave (i * 0.2)) (0.4 * wave (i * 0.2 + 0.25)) - phase speed)
    away a b = root ((u - a) * (u - a) + (v - b) * (v - b))

speed :: Signal
speed = knob "speed" 0.2 (0, 2)

-- A soft dot that jumps on the beat.
dot :: Picture
dot (Point u v) = glow (rgb 1 0.8 0.4) . clamp 0 1 $ 1.3 - 6 * root (u * u + v * v)

comets :: Picture
comets = trail 0.9 $ dot . shift 0.6 0 . spin (time / 2) . mirror

-- Neighbours and the past: heat drifts up from below, blurs and cools.
fire :: Picture
fire = palette flame . red . burn
  where
    burn = remember (canvas 24) $ \before -> sparks `lighten` dim 0.93 . soft 0.06 before . shift 0 0.08
    sparks (Point u v) = grey $ above (-0.85) v * clamp 0 1 (3 * noise (u * 4) (time * 3) - 0.8)

-- Canvases first, then the mapping to real lights, then layers. Hooks reach all of it.
tree :: Layer
tree = fromSide fire
       `over` fromAbove comets
       `over` hook speed (const beat) (fromAbove (ripples . spin (time / 20)))
  where beat = range 0.2 1.5 . play ring $ every 4 rev (euclid 3 8)

-- Memory on other nodes: one number, and one for every light.
swell :: Layer
swell = dither 12 $ fromAbove (\at -> palette ocean (smooth 0.9 beat * (1 - near at)))
  where beat = play ring (euclid 3 8)
        near (Point u v) = 0.5 * root (u * u + v * v)

-- A graph is only a name used twice. The fire is worked out once.
haze :: Layer
haze = fromSide $ hot `add` (dim 0.6 . soft 0.25 hot)
  where hot = drawn 24 fire

-- The Nim preview's Halftone: a few big spots, as wide as they're bright, over a dithered canvas. The size
-- breathes, and the mapping turns whatever the canvas is doing.
aurora :: Picture
aurora (Point u v) = dim (clamp 0 1 (3 * n - 0.7)) . palette party . part $ n + time / 60
  where n = noise (1.7 * u + 40) (1.7 * v + 40 - time / 4)
        party = [rgb 0.5 0 0.8, rgb 0.9 0 0.2, rgb 1 0.5 0, rgb 0.1 0.6 0.3, rgb 0 0.2 1, rgb 0.5 0 0.8]

halftone :: Layer
halftone = fromAbove $ spots size 0.3 1 (diffuse 4 . onto 12 $ aurora) . spin (time / 30)
  where size = knob "size" 0.9 (0.3, 2.5) + 0.33 * wave (phase (5 / 60))

effects :: [(String, Layer)]
effects = [("halftone", halftone), ("swell", swell), ("haze", haze), ("climb", climb), ("ripples", fromAbove ripples), ("comets", fromAbove comets), ("fire", fromSide fire), ("tree", tree)]
