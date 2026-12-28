-- Colours, and how layers meet.
module Light where

import Pattern
import Signal

data Light = Light { red, green, blue, cover :: Signal }

instance Changes Light where
  change f (Light r g b c) = case f [r, g, b, c] of
    [r', g', b', c'] -> Light r' g' b' c'
    _ -> error "a light has four parts"

instance InTime Light where
  late d = change (retime (subtract (fromRational d)) 1)
  slow k = change (retime (* fromRational (1 / k)) (fromRational (1 / k)))

rgb :: Signal -> Signal -> Signal -> Light
rgb r g b = Light r g b 1

glow :: Light -> Signal -> Light              -- where it is dark, what's below shows
glow (Light r g b c) a = Light r g b (c * a)

palette :: [Light] -> Signal -> Light         -- evenly spaced colours, 0 to 1
palette cs a = Light (mix red) (mix green) (mix blue) (mix cover)
  where n = fromIntegral (length cs - 1)
        mix part' = sum [ part' c * higher 0 (1 - abs (at - fromIntegral i))
                        | (i, c) <- zip [0 :: Int ..] cs ]
        at = clamp 0 n (a * n)

over, add :: Light -> Light -> Light          -- top first
over (Light r g b c) (Light r' g' b' c') =
  Light (choose c r r') (choose c g g') (choose c b b') (c + c' * (1 - c))
add (Light r g b c) (Light r' g' b' c') =
  Light (r * c + r' * c') (g * c + g' * c') (b * c + b' * c') 1
infixr 5 `over`, `add`
