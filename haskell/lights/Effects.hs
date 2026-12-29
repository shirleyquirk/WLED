-- | What it is like to write one.
module Effects (effects, climb, ripples, fractal, tree) where

import Light
import Pattern
import Signal

ocean, ember :: [Light]
ocean = [rgb 0 0 0.1, rgb 0 0.3 0.6, rgb 0.6 1 0.9]
ember = [rgb 0.2 0 0, rgb 1 0.3 0, rgb 1 0.9 0.5]

pluck, ring :: Env
pluck = Env {attack = 0.01, decay = 0.1, sustain = 0.2, release = 0.02}
ring =
  Env
    { attack = 0.03,
      decay = 0.1,
      sustain = 0.6,
      release = knob "release" 0.5 (0.05, 1.5)
    }

-- | A rhythm that climbs the tree: each height hears it a little later.
climb :: Light
climb = palette ember (delay height (play ring (euclid 3 8)))

-- | A loop: five ripples from five places.
ripples :: Light
ripples = palette ocean (named "water" (0.5 + 0.1 * sum [ripple (fromInteger number) | number <- [1 .. 5]]))
  where
    ripple number = wave (4 * distanceTo (centre number) - phase speed)
    -- Five centres, evenly round a circle.
    centre number = (0.4 * wave (number * 0.2), 0.4 * wave (number * 0.2 + 0.25))
    distanceTo (cx, cy) = root ((x - cx) * (x - cx) + (y - cy) * (y - cy))
    speed = knob "speed" 0.2 (0, 2)

-- | Recursion: a folded kaleidoscope.
fractal :: Light
fractal = palette ocean (fold (5 :: Int) x y)
  where
    fold 0 u v = clamp 0 1 (1 - root (u * u + v * v))
    fold level u v = fold (level - 1) (abs u * 1.5 - 0.5 - v * turn) (abs v * 1.5 - 0.4 + u * turn)
    turn = 0.3 * wave (time / 16)

-- | Changed from outside: the rhythm drives the ripples, sparks climb over them.
tree :: Light
tree = hook "release" (const 0.2) sparks `over` hook "speed" (const beat) (hook "water" (* breath) ripples)
  where
    sparks = glow climb (delay height (play ring (every 4 rev (euclid 3 8))))
    beat = range 0.2 1.5 (play pluck (euclid 5 8))
    breath = range 0.6 1 (slow 4 (sine time))

-- | Everything that gets built, by name.
effects :: [(String, Light)]
effects = [("climb", climb), ("ripples", ripples), ("fractal", fractal), ("tree", tree)]
