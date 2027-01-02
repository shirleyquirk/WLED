{-# LANGUAGE NoFieldSelectors #-}
-- | The graph a patch builds: numbered nodes, and the sums between them. "Patch" makes one, "Meaning"
-- says what one looks like, and "Format" turns one into bytes.
module Graph
  ( -- * Nodes
    Wire, Nodes, Node (..), Op (..), Overlap (..), Bound (..)
    -- * Numbers
  , Number (..), Field (..), Rule (..), Range, Colours, Colour (..), Point (..)
  , exactly, within, anything, time, knob, wave, quantise, clamp, root, larger, angle, nearest, palette
  ) where

import Data.Map.Lazy (Map)

-- | A wire is the number of the node it comes out of.
type Wire = Int

type Nodes = Map Wire Node

data Node = Node { title :: String, op :: Op }

data Op
  = Cells Int Int
  | Fill !Wire Colour
  | Diffuse Double !Wire
  | Stamp Overlap Bound Point Number Number Colour   -- ^ its middle, and how far it goes to each side, and up and down
  | Draw Int Int !Wire
  | Before Int Int !Wire            -- ^ what a grid was on the last tick: the only way to make a loop
  | Lighten !Wire !Wire
  | Dim Number !Wire
  | Place
  | Look Point !Wire
  | Over !Wire !Wire

-- | Where stamps overlap: the brightest wins, or later ones lie on top of earlier ones.
data Overlap = Brightest | OnTop

-- | What nothing in a stamp can show outside of.
data Bound = Round | Square

-- | A number that changes over time. One from a grid's cells, or from the lights, has a value for each of them.
data Number
  = Const Double
  | Time
  | Knob String Double (Double, Double)
  | Each Wire Field
  | Beside Wire Int Int Field      -- ^ a cell so many across and up from this one
  | Inside Field                   -- ^ where we are in a stamp: 0 in the middle, 1 at the edge of its bound
  | Sum Rule [Number]

-- | What a sum does. `exactly` gives its answer, and `within` the lowest and highest it can be. The second is what lets
-- the compiler know how far a circle can reach.
data Rule
  = Plus | Minus | Times | Divide | Larger
  | Size | Sign | Wave | Root
  | Angle                          -- ^ which way a point is from 0: 0 is right, 0.25 is up
  | Nearest                        -- ^ how far along a bezier the nearest place is: see `nearest`
  | Clamp Double Double
  | Quantise Int
  | Pick Colours Field             -- ^ one part of a colour from a palette
  deriving (Eq, Ord, Show)

-- | Evenly spaced colours: red, green and blue.
type Colours = [(Double, Double, Double)]

type Range = (Double, Double)

data Field = X | Y | Red | Green | Blue
  deriving (Eq, Ord, Enum, Show)

data Colour = Colour { red, green, blue, cover :: Number }
data Point = Point { x, y :: Number }

exactly :: Rule -> [Double] -> Double
exactly rule ns = case (rule, ns) of
  (Plus, [a, b]) -> a + b
  (Minus, [a, b]) -> a - b
  (Times, [a, b]) -> a * b
  (Divide, [a, b]) -> if b == 0 then 0 else a / b
  (Larger, [a, b]) -> max a b
  (Size, [a]) -> abs a
  (Sign, [a]) -> signum a
  (Wave, [a]) -> sin (2 * pi * a)
  (Root, [a]) -> sqrt (max 0 a)
  (Clamp low high, [a]) -> max low (min high a)
  (Quantise n, [a]) -> let top = fromIntegral (n - 1) in fromIntegral (round (max 0 (min 1 a) * top) :: Int) / top
  (Angle, [x, y]) -> let a = atan2 y x / (2 * pi) in if a < 0 then a + 1 else a
  (Nearest, [x, y, bx, by, cx, cy]) -> nearestOn (x, y) (bx, by) (cx, cy)
  (Pick colours part, [a]) ->
    let levels = map (channel part) colours
        at = max 0 (min 1 a) * fromIntegral (length levels - 1)
        i = min (length levels - 2) (floor at)
        f = at - fromIntegral i
    in (levels !! i) * (1 - f) + (levels !! (i + 1)) * f
  _ -> error "a sum with the wrong number of inputs"

within :: Rule -> [Range] -> Range
within rule rs = case (rule, rs) of
  (Plus, [(a, b), (c, d)]) -> (a + c, b + d)
  (Minus, [(a, b), (c, d)]) -> (a - d, b - c)
  (Times, [r, q]) -> corners (*) r q
  (Divide, [r, (c, d)]) -> if c <= 0 && d >= 0 then anything else corners (/) r (c, d)
  (Larger, [(a, b), (c, d)]) -> (max a c, max b d)
  (Size, [(a, b)]) -> (if a <= 0 && b >= 0 then 0 else min (abs a) (abs b), max (abs a) (abs b))
  (Angle, _) -> (0, 1)
  (Nearest, _) -> (0, 1)
  (Wave, [(a, b)]) -> if a == b then (exactly Wave [a], exactly Wave [a]) else (-1, 1)
  (Pick colours part, _) -> let levels = map (channel part) colours in (minimum levels, maximum levels)
  (_, [(a, b)]) -> (exactly rule [a], exactly rule [b])   -- the rest never fall as their number rises
  _ -> error "a sum with the wrong number of inputs"

-- | The best of nine places along the bezier from 0, bending towards b, to c. Then two steps of Newton's way to the exact one.
nearestOn :: (Double, Double) -> (Double, Double) -> (Double, Double) -> Double
nearestOn (x, y) (bx, by) (cx, cy) = step (step best)
  where
    (ax, ay) = (cx - 2 * bx, cy - 2 * by)
    off t = (t * (t * ax + 2 * bx) - x, t * (t * ay + 2 * by) - y)
    best = snd (minimum [ (u * u + v * v, t) | i <- [0 .. 8 :: Int], let { t = fromIntegral i / 8; (u, v) = off t } ])
    step t =
      let (u, v) = off t
          (du, dv) = (2 * (t * ax + bx), 2 * (t * ay + by))
          bend = du * du + dv * dv + 2 * (u * ax + v * ay)
      in if bend > 0 then max 0 (min 1 (t - (u * du + v * dv) / bend)) else t

channel :: Field -> (Double, Double, Double) -> Double
channel part (r, g, b) = case part of { Red -> r; Green -> g; _ -> b }

anything :: Range
anything = (-1 / 0, 1 / 0)

corners :: (Double -> Double -> Double) -> Range -> Range -> Range
corners f (a, b) (c, d) = (minimum all4, maximum all4)
  where all4 = [ if isNaN v then 0 else v | v <- [f a c, f a d, f b c, f b d] ]

instance Num Number where
  a + b = Sum Plus [a, b]
  a - b = Sum Minus [a, b]
  a * b = Sum Times [a, b]
  abs a = Sum Size [a]
  signum a = Sum Sign [a]
  fromInteger = Const . fromInteger

instance Fractional Number where
  a / b = Sum Divide [a, b]
  fromRational = Const . fromRational

time :: Number
time = Time

knob :: String -> Double -> (Double, Double) -> Number
knob = Knob

-- | From -1 to 1 and back, once for every 1.
wave :: Number -> Number
wave a = Sum Wave [a]

clamp :: Double -> Double -> Number -> Number
clamp low high a = Sum (Clamp low high) [a]

root :: Number -> Number
root a = Sum Root [a]

-- | So many steps, from 0 to 1.
quantise :: Int -> Number -> Number
quantise n a = Sum (Quantise n) [a]

larger :: Number -> Number -> Number
larger a b = Sum Larger [a, b]

-- | Which way this is from 0, from 0 to 1: across, then up.
angle :: Number -> Number -> Number
angle x y = Sum Angle [x, y]

-- | How far along a bezier is nearest to a point, from 0 to 1. It goes from the first point towards the second, and ends at
-- the third.
nearest :: Point -> (Point, Point, Point) -> Number
nearest (Point x y) (Point ax ay, Point bx by, Point cx cy) = Sum Nearest [x - ax, y - ay, bx - ax, by - ay, cx - ax, cy - ay]

palette :: Colours -> Number -> Colour
palette colours a = Colour (part Red) (part Green) (part Blue) 1
  where part field = Sum (Pick colours field) [a]
