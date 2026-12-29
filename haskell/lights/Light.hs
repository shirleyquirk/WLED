-- Colours, canvases, and how layers meet.
module Light where

import System.IO.Unsafe (unsafePerformIO)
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

-- A canvas is a colour for every point, from -1 to 1 each way. No size, no pixels.
data Point   = Point Signal Signal
type Picture = Point -> Light

-- A real light is somewhere in the room. A layer is a colour for every such place, and a
-- mapping turns a picture into one. Mixing up the two is a type error.
data Place = Place { left, deep, height :: Signal }
type Layer = Place -> Light

fromAbove, fromSide :: Picture -> Layer
fromAbove p at = p (Point (left at) (deep at))
fromSide  p at = p (Point (left at) (height at * 2 - 1))

-- Layers and pictures meet the same way. On top first.
class Meets a where
  meet :: (Light -> Light -> Light) -> a -> a -> a
instance Meets Light where meet = id
instance Meets b => Meets (a -> b) where meet f g h at = meet f (g at) (h at)

over, add, lighten :: Meets a => a -> a -> a
over = meet $ \(Light r g b c) (Light r' g' b' c') ->
  Light (choose c r r') (choose c g g') (choose c b b') (c + c' * (1 - c))
add = meet $ \(Light r g b c) (Light r' g' b' c') ->
  Light (r * c + r' * c') (g * c + g' * c') (b * c + b' * c') 1
lighten = meet $ \(Light r g b c) (Light r' g' b' c') ->
  Light (higher r r') (higher g g') (higher b b') (higher c c')
infixr 5 `over`, `add`, `lighten`

-- Ways to bend space: put them after a picture, as in  sea . spin 0.1 . mirror
spin :: Signal -> Point -> Point
spin turns (Point u v) = Point (u * c - v * s) (u * s + v * c)
  where { s = wave turns; c = wave (turns + 0.25) }

zoom :: Signal -> Point -> Point
zoom k (Point u v) = Point (u / k) (v / k)

shift :: Signal -> Signal -> Point -> Point
shift du dv (Point u v) = Point (u - du) (v - dv)

mirror :: Point -> Point
mirror (Point u v) = Point (abs u) v

-- The past, and the neighbours -------------------------------------------------------

-- One idea gives trails, blur, fire and feedback: the next picture, worked out from the last one.
{-# NOINLINE remember #-}
remember :: Int -> (Picture -> Picture) -> Picture
remember n f = unsafePerformIO $ do
  k <- newName
  let memory = Memory [k] n [red now, green now, blue now, cover now]
      now = f before (Point (node (Here 0) []) (node (Here 1) []))
      before (Point u v) = Light (at 0) (at 1) (at 2) (at 3)
        where at i = node (Look i memory) [u, v]
  return before

dim :: Signal -> Light -> Light
dim k (Light r g b c) = Light (r * k) (g * k) (b * k) (c * k)

trail :: Signal -> Picture -> Picture
trail k p = remember 30 $ \before -> p `lighten` dim k . before

soft :: Signal -> Picture -> Picture              -- a mix of four neighbours
soft d p at = dim 0.25 (foldr1 plus [ p (shift u v at) | (u, v) <- [(d, 0), (-d, 0), (0, d), (0, -d)] ])
  where plus (Light r g b c) (Light r' g' b' c') = Light (r + r') (g + g') (b + b') (c + c')
