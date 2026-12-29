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

-- One block, for any node: this tick's values, worked out from the last tick's. The first argument
-- says where values are kept: over a canvas, one for every light, or a single one for the whole show.
data Keep at = Keep Grid at (at -> [Signal])

canvas :: Int -> Keep Point
canvas n = Keep (Cells n) (Point (node (Here 0) []) (node (Here 1) [])) (\(Point u v) -> [u, v])

everyLight :: Keep Place                      -- lights have no neighbours, so this is always your own
everyLight = Keep Lights (Place (node (Here 0) []) (node (Here 1) []) (node (Here 2) [])) (const [])

single :: Keep ()
single = Keep (Cells 1) () (const [0, 0])

-- What can be kept: anything made of up to four signals, each from 0 to 1.
class Parts a where
  parts :: a -> [Signal]
  built :: [Signal] -> a
instance Parts Signal where { parts s = [s]; built = head }
instance Parts Light where
  parts (Light r g b c) = [r, g, b, c]
  built ps = case ps of { r : g : b : c : _ -> Light r g b c; _ -> error "a light has four parts" }

{-# NOINLINE remember #-}
remember :: Parts a => Keep at -> ((at -> a) -> at -> a) -> at -> a
remember (Keep where' here flat) f = unsafePerformIO $ do
  k <- newName
  let first = Memory [k] where' (parts (f before here))
      before at = built [ node (Look i first) (flat at) | i <- [0 .. 3] ]
      memory = same first
  return (\at -> built [ node (Look i memory) (flat at) | i <- [0 .. 3] ])

dim :: Signal -> Light -> Light
dim k (Light r g b c) = Light (r * k) (g * k) (b * k) (c * k)

trail :: Signal -> Picture -> Picture
trail k p = remember (canvas 30) $ \before -> p `lighten` dim k . before

-- Draw it once and look it up after that: for a picture that costs a lot and gets asked for often.
drawn :: Parts a => Int -> (Point -> a) -> Point -> a
drawn n p = remember (canvas n) (const p)

-- A picture that has been drawn has cells. What works on cells, not points, needs one of these.
newtype Drawn = Drawn Memory

onto :: Int -> Picture -> Drawn
onto n p = Drawn (same (unsafePerformIO (newName >>= \k -> return (Memory [k] (Cells n) (parts (p here))))))
  where here = Point (node (Here 0) []) (node (Here 1) [])

-- Fewer shades, passing on what's owed to the next cells (Floyd and Steinberg). Each cell waits for the one before
-- it, so this can't be written as a function of a point: it's a block built into the board's player.
diffuse :: Signal -> Drawn -> Drawn
diffuse shades (Drawn m) = case grid m of
  Cells n -> Drawn (same m { name = 0 : name m, grid = Diffused n, cell = cell m ++ [shades] })
  _       -> error "it already has fewer shades"

-- Each cell a soft round spot, and spots may overlap. Size is a radius in cells, up to 2.5. Soft goes from a flat disc
-- to a peak. Swell is how far a cell's brightness decides its size. Only worked out where asked.
spots :: Signal -> Signal -> Signal -> Drawn -> Picture
spots size softness swell (Drawn m) (Point u v) = built [ node (Look i m) [u, v, size, softness, swell] | i <- [0 .. 3] ]

-- A mix of nearby points, each with a weight. Only a canvas has nearby points.
kernel :: Parts a => [(Signal, Signal, Signal)] -> (Point -> a) -> Point -> a
kernel spots p at = built (foldr1 (zipWith (+)) [ map (* w) (parts (p (shift u v at))) | (u, v, w) <- spots ])

soft :: Parts a => Signal -> (Point -> a) -> Point -> a
soft d = kernel [(d, 0, 0.25), (-d, 0, 0.25), (0, d, 0.25), (0, -d, 0.25)]

-- One number that takes its time: it keeps the share k of what it was, every tick.
smooth :: Signal -> Signal -> Signal
smooth k s = remember single (\before () -> before () * k + s * (1 - k)) ()

-- Fewer levels of brightness, right on average: each light carries its own remainder to the next tick.
dither :: Signal -> Layer -> Layer
dither n p at = Light (level r r') (level g g') (level b b') c
  where
    Light r g b c = p at
    Light r' g' b' _ = remember everyLight (\before here -> next (before here) (p here)) at
    next (Light a b'' c' d) (Light x y z _) = Light (step a x) (step b'' y) (step c' z) d
    step a x = part (a + part (x * n))
    level x carried = (whole (x * n) + above (part (x * n)) carried) / n
