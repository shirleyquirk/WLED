{-# LANGUAGE NoFieldSelectors #-}
-- | The graph a patch builds: numbered nodes, and the sums between them. "Patch" makes one, "Meaning"
-- says what one looks like, and "Format" turns one into bytes.
module Graph
  ( -- * Nodes
    Wire, Nodes, Node (..), Op (..), Overlap (..)
    -- * Numbers
  , Number (..), Field (..), Rule (..), Range, Colours, Colour (..), Point (..)
  , sources, exactly, within, anything, time, knob, wave, quantise, clamp, root, larger, palette
  ) where

import Data.List (nub)
import Data.Map.Lazy (Map)

-- | A wire is the number of the node it comes out of.
type Wire = Int

type Nodes = Map Wire Node

data Node = Node { title :: String, op :: Op }

data Op
  = Cells Int Int
  | Fill !Wire Colour
  | Diffuse Double !Wire
  | Stamp Overlap Point Number Colour
  | Draw Int Int !Wire
  | Before Int Int !Wire            -- ^ what a grid was on the last tick: the only way to make a loop
  | Lighten !Wire !Wire
  | Dim Number !Wire
  | Place
  | Look Point !Wire
  | Over !Wire !Wire
  | Keep Number                     -- ^ a number that's used more than once. In the bytes it's only its sums

-- | Where stamps overlap: the brightest wins, or later ones lie on top of earlier ones.
data Overlap = Brightest | OnTop

-- | A number that changes over time. One from a grid's cells, or from the lights, has a value for each of them.
data Number
  = Const Double
  | Time
  | Knob String Double (Double, Double)
  | Each Wire Field
  | Beside Wire Int Int Field      -- ^ a cell so many across and up from this one
  | Inside Field                   -- ^ where we are in a stamp: 0 in the middle, 1 at its edge
  | Sum Rule [Number]
  | Kept !Wire [Wire]              -- ^ a number that's a node, and its `sources`

-- | The grids, or the lights, that a number has a value for each of.
sources :: Number -> [Wire]
sources n = case n of
  Each w _ -> [w]
  Beside w _ _ _ -> [w]
  Sum _ ns -> nub (concatMap sources ns)
  Kept _ ws -> ws
  _ -> []

-- | What a sum does. `exactly` gives its answer, and `within` the lowest and highest it can be. The second is what lets
-- the compiler know how far a circle can reach.
data Rule
  = Plus | Minus | Times | Divide | Larger
  | Size | Sign | Wave | Root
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
  (Wave, [(a, b)]) -> if a == b then (exactly Wave [a], exactly Wave [a]) else (-1, 1)
  (Pick colours part, _) -> let levels = map (channel part) colours in (minimum levels, maximum levels)
  (_, [(a, b)]) -> (exactly rule [a], exactly rule [b])   -- the rest never fall as their number rises
  _ -> error "a sum with the wrong number of inputs"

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

palette :: Colours -> Number -> Colour
palette colours a = Colour (part Red) (part Green) (part Blue) 1
  where part field = Sum (Pick colours field) [a]
