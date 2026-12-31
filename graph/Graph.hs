{-# LANGUAGE NoFieldSelectors, OverloadedRecordDot #-}
-- | The graph a patch builds: numbered nodes, and the sums between them. This is what a board would be sent.
-- "Patch" makes one, and "Meaning" says what one looks like.
module Graph
  ( -- * Nodes
    Wire, Nodes, Node (..), Op (..), Overlap (..)
    -- * Numbers
  , Number (..), Field (..), Rule (..), Range, Colour (..), Point (..)
  , anything, time, knob, wave, quantise, clamp, root, palette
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
  | Stamp Overlap Point Number Colour
  | Draw Int Int !Wire
  | Before Int Int !Wire            -- ^ what a grid was on the last tick: the only way to make a loop
  | Lighten !Wire !Wire
  | Dim Number !Wire
  | Place
  | Look Point !Wire
  | Over !Wire !Wire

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

-- | What a sum does to numbers, and to the lowest and highest they can be. The second is what lets the
-- compiler know how far a circle can reach without looking inside anything.
data Rule = Rule { exactly :: [Double] -> Double, within :: [Range] -> Range }

type Range = (Double, Double)

data Field = X | Y | Red | Green | Blue
  deriving (Eq, Ord, Show)

data Colour = Colour { red, green, blue, cover :: Number }
data Point = Point { x, y :: Number }

instance Num Number where
  (+) = both (+) (\(a, b) (c, d) -> (a + c, b + d))
  (-) = both (-) (\(a, b) (c, d) -> (a - d, b - c))
  (*) = both (*) (corners (*))
  abs = one abs (\(a, b) -> (if a <= 0 && b >= 0 then 0 else min (abs a) (abs b), max (abs a) (abs b)))
  signum = rising signum
  fromInteger = Const . fromInteger

instance Fractional Number where
  (/) = both safely (\r (c, d) -> if c <= 0 && d >= 0 then anything else corners (/) r (c, d))
    where safely a b = if b == 0 then 0 else a / b
  fromRational = Const . fromRational

anything :: Range
anything = (-1 / 0, 1 / 0)

corners :: (Double -> Double -> Double) -> Range -> Range -> Range
corners f (a, b) (c, d) = (minimum all4, maximum all4)
  where all4 = [ if isNaN v then 0 else v | v <- [f a c, f a d, f b c, f b d] ]

one :: (Double -> Double) -> (Range -> Range) -> Number -> Number
one f range a = Sum (Rule (f . head) (range . head)) [a]

both :: (Double -> Double -> Double) -> (Range -> Range -> Range) -> Number -> Number -> Number
both f range a b = Sum (Rule (\xs -> f (head xs) (xs !! 1)) (\rs -> range (head rs) (rs !! 1))) [a, b]

-- | A sum whose answer never falls as its number rises.
rising :: (Double -> Double) -> Number -> Number
rising f = one f (\(a, b) -> (f a, f b))

time :: Number
time = Time

knob :: String -> Double -> (Double, Double) -> Number
knob = Knob

-- | From -1 to 1 and back, once for every 1.
wave :: Number -> Number
wave = one turn (\(a, b) -> if a == b then (turn a, turn a) else (-1, 1))
  where turn a = sin (2 * pi * a)

clamp :: Double -> Double -> Number -> Number
clamp low high = rising (max low . min high)

root :: Number -> Number
root = rising (sqrt . max 0)

-- | So many steps, from 0 to 1.
quantise :: Int -> Number -> Number
quantise n = rising (\a -> fromIntegral (round (max 0 (min 1 a) * top) :: Int) / top)
  where top = fromIntegral (n - 1)

-- | Evenly spaced colours, from 0 to 1.
palette :: [(Double, Double, Double)] -> Number -> Colour
palette colours a = Colour (part (\(r, _, _) -> r)) (part (\(_, g, _) -> g)) (part (\(_, _, b) -> b)) 1
  where
    part which = let levels = map which colours in one (mix levels) (const (minimum levels, maximum levels)) a
    mix levels v =
      let at = max 0 (min 1 v) * fromIntegral (length levels - 1)
          i = min (length levels - 2) (floor at)
          f = at - fromIntegral i
      in (levels !! i) * (1 - f) + (levels !! (i + 1)) * f
