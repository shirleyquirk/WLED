-- | A patch is a graph. Each line of a patch makes a node, and the name it's given is the wire.
-- The kinds of wire are types, so a wire can't go into the wrong kind of socket.
--
-- A sketch to argue about the shape of the thing. Slow on purpose, and not in the style of haskell/STYLE.md yet.
module Graph
  ( -- * Wires
    Number, Grid, Shape, Lights, Colour (..), Point (..)
    -- * Numbers
  , time, knob, wave, quantise, clamp, palette
    -- * Grids: a width, a height, and a colour in each cell
  , cells, position, colour, bright, fill, diffuse, draw, trail, loop, lighten, dim
    -- * Shapes: no pixels
  , circle
    -- * Lights
  , place, turned, look, over
    -- * Running it
  , Patch, Node (..), Op (..), Wire, Value (..), build, run
  ) where

import Control.Monad.State.Strict
import qualified Data.Map.Strict as Map
import Data.Map.Strict (Map)
import Data.List (foldl')

type Wire = Int

newtype Grid = Grid Wire
newtype Shape = Shape Wire
newtype Lights = Lights Wire

-- | A number that changes over time. One from a grid's cells, or from the lights, has a value for each of them.
data Number
  = Const Double
  | Time
  | Knob String Double (Double, Double)
  | Each Wire Field
  | Sum String ([Double] -> Double) [Number]

data Field = X | Y | Red | Green | Blue
  deriving (Eq, Ord, Show)

data Colour = Colour { red, green, blue, cover :: Number }
data Point = Point Number Number

data Op
  = Cells Int Int
  | Fill Wire Colour
  | Diffuse Double Wire
  | Circle Point Number Colour
  | Draw Int Int Wire
  | Before Int Int Wire            -- ^ what a grid was on the last tick: the only way to make a loop
  | Lighten Wire Wire
  | Dim Number Wire
  | Place
  | Look Point Wire
  | Over Wire Wire

data Node = Node { title :: String, op :: Op }

type Patch = State (Map Wire Node)

node :: String -> Op -> Patch Wire
node name o = do
  nodes <- get
  let wire = Map.size nodes
  put (Map.insert wire (Node name o) nodes)
  pure wire

-- Numbers ---------------------------------------------------------------------

instance Num Number where
  (+) = both "+" (+)
  (-) = both "-" (-)
  (*) = both "*" (*)
  abs = one "abs" abs
  signum = one "sign" signum
  fromInteger = Const . fromInteger

instance Fractional Number where
  (/) = both "/" (\a b -> if b == 0 then 0 else a / b)
  fromRational = Const . fromRational

one :: String -> (Double -> Double) -> Number -> Number
one name f a = Sum name (f . head) [a]

both :: String -> (Double -> Double -> Double) -> Number -> Number -> Number
both name f a b = Sum name (\xs -> f (head xs) (xs !! 1)) [a, b]

time :: Number
time = Time

knob :: String -> Double -> (Double, Double) -> Number
knob = Knob

-- | From -1 to 1 and back, once for every 1.
wave :: Number -> Number
wave = one "wave" (\a -> sin (2 * pi * a))

clamp :: Double -> Double -> Number -> Number
clamp low high = one "clamp" (max low . min high)

-- | So many steps, from 0 to 1.
quantise :: Int -> Number -> Number
quantise n = one "quantise" (\a -> fromIntegral (round (max 0 (min 1 a) * top) :: Int) / top)
  where top = fromIntegral (n - 1)

-- | Evenly spaced colours, from 0 to 1.
palette :: [(Double, Double, Double)] -> Number -> Colour
palette colours a = Colour (part (\(r, _, _) -> r)) (part (\(_, g, _) -> g)) (part (\(_, _, b) -> b)) 1
  where
    part which = one "palette" (mix (map which colours)) a
    mix levels v =
      let at = max 0 (min 1 v) * fromIntegral (length levels - 1)
          i = min (length levels - 2) (floor at)
          f = at - fromIntegral i
      in (levels !! i) * (1 - f) + (levels !! (i + 1)) * f

-- Nodes -------------------------------------------------------------------------

cells :: Int -> Int -> Patch Grid
cells w h = Grid <$> node "cells" (Cells w h)

-- | Where the middle of each cell is, from -1 to 1.
position :: Grid -> Point
position (Grid g) = Point (Each g X) (Each g Y)

colour :: Grid -> Colour
colour (Grid g) = Colour (Each g Red) (Each g Green) (Each g Blue) 1

bright :: Grid -> Number
bright g = Sum "max" maximum [red c, green c, blue c] where c = colour g

fill :: Grid -> Colour -> Patch Grid
fill (Grid g) c = Grid <$> node "fill" (Fill g c)

-- | Fewer shades, with what's left over passed on to the cells after it.
diffuse :: Int -> Grid -> Patch Grid
diffuse shades (Grid g) = Grid <$> node "diffuse" (Diffuse (fromIntegral shades) g)

-- | A circle. If any of its numbers comes from a grid's cells, that's a circle for each cell.
circle :: Point -> Number -> Colour -> Patch Shape
circle at radius c = Shape <$> node "circle" (Circle at radius c)

-- | Shapes have no pixels until they're drawn.
draw :: Int -> Int -> Shape -> Patch Grid
draw w h (Shape s) = Grid <$> node "draw" (Draw w h s)

lighten :: Grid -> Grid -> Patch Grid
lighten (Grid a) (Grid b) = Grid <$> node "lighten" (Lighten a b)

dim :: Number -> Grid -> Patch Grid
dim k (Grid g) = Grid <$> node "dim" (Dim k g)

-- | Feedback: gives you what the result was on the last tick.
loop :: Int -> Int -> (Grid -> Patch Grid) -> Patch Grid
loop w h body = do
  memory <- node "memory" (Before w h 0)
  Grid out <- body (Grid memory)
  modify (Map.insert memory (Node "memory" (Before w h out)))
  pure (Grid out)

-- | Reverb for light: what's drawn, on top of what was there before, fading.
trail :: Number -> Int -> Int -> Shape -> Patch Grid
trail k w h s = do
  now <- draw w h s
  loop w h $ \before -> dim k before >>= lighten now

-- | Where each light is, from above.
place :: Patch Point
place = (\p -> Point (Each p X) (Each p Y)) <$> node "place" Place

turned :: Number -> Point -> Point
turned a (Point x y) = Point (x * c - y * s) (x * s + y * c)
  where { s = wave a; c = wave (a + 0.25) }

-- | What each light sees: a grid, or a shape that was never drawn.
class Seen a where wire :: a -> Wire
instance Seen Grid where wire (Grid g) = g
instance Seen Shape where wire (Shape s) = s

look :: Seen a => Point -> a -> Patch Lights
look at seen = Lights <$> node "look" (Look at (wire seen))

over :: Lights -> Lights -> Patch Lights
over (Lights a) (Lights b) = Lights <$> node "over" (Over a b)

build :: Patch Lights -> (Wire, Map Wire Node)
build p = let (Lights out, nodes) = runState p Map.empty in (out, nodes)

-- What a graph means: worked out plainly, tick by tick ------------------------------

type Rgba = [Double]

data Value
  = Pixels Int Int (Map Int Rgba)
  | Circles [(Double, Double, Double, Rgba)]
  | Spots [(Double, Double)]
  | Lit [Rgba]

-- | Every node's value on each tick, for lights at these places.
run :: Map Wire Node -> [(Double, Double)] -> [Double] -> [Map Wire Value]
run nodes places = drop 1 . scanl tick Map.empty
  where
    tick before t = foldl' (\now (w, n) -> Map.insert w (value before now t (op n)) now) Map.empty (Map.toAscList nodes)
    blank = [0, 0, 0, 0]

    value before now t o = case o of
      Cells w h -> Pixels w h (Map.fromList [ (i, blank) | i <- [0 .. w * h - 1] ])
      Before w h g -> Map.findWithDefault (Pixels w h (Map.fromList [ (i, blank) | i <- [0 .. w * h - 1] ])) g before
      Fill g c | Pixels w h px <- now Map.! g -> Pixels w h (Map.fromList [ (i, rgba now t c i) | i <- Map.keys px ])
      Dim k g | Pixels w h px <- now Map.! g -> Pixels w h (Map.mapWithKey (\i -> map (* number now t i k)) px)
      Lighten a b | Pixels w h p <- now Map.! a, Pixels w' h' q <- now Map.! b ->
        if (w, h) /= (w', h') then error "these grids aren't the same size: draw one again" else Pixels w h (Map.unionWith (zipWith max) p q)
      Diffuse shades g | Pixels w h px <- now Map.! g -> Pixels w h (passOn shades w h px)
      Circle (Point x y) r c ->
        Circles [ (number now t i x, number now t i y, number now t i r, rgba now t c i) | i <- [0 .. count now [x, y, r, red c, green c, blue c, cover c] - 1] ]
      Draw w h s -> Pixels w h (Map.fromList [ (i, seen (now Map.! s) (middle w h i)) | i <- [0 .. w * h - 1] ])
      Place -> Spots places
      Look (Point x y) s -> Lit [ seen (now Map.! s) (number now t i x, number now t i y) | i <- [0 .. length places - 1] ]
      Over a b | Lit p <- now Map.! a, Lit q <- now Map.! b -> Lit (zipWith (\u v -> zipWith (\c d -> c + d * (1 - last u)) u v) p q)
      _ -> error "a wire of the wrong kind: the types stop this"

    rgba now t (Colour r g b a) i = let k = number now t i a in [ number now t i c * k | c <- [r, g, b] ] ++ [k]

    number now t i n = case n of
      Const v -> v
      Time -> t
      Knob _ v _ -> v
      Sum _ f xs -> f (map (number now t i) xs)
      Each w field -> case (now Map.! w, field) of
        (Pixels wide high _, X) -> fst (middle wide high i)
        (Pixels wide high _, Y) -> snd (middle wide high i)
        (Pixels _ _ px, _) -> (px Map.! i) !! (case field of { Red -> 0; Green -> 1; _ -> 2 })
        (Spots ps, X) -> fst (ps !! i)
        (Spots ps, _) -> snd (ps !! i)
        _ -> error "only cells and lights have a number each"

    -- One circle, or one for each cell. Two different grids can't both decide.
    count now ns = case Map.toList (Map.fromList [ (w, size (now Map.! w)) | w <- concatMap froms ns ]) of
      [] -> 1
      sizes | all ((== snd (head sizes)) . snd) sizes -> product (snd (head sizes))
            | otherwise -> error "a circle for each cell of which grid? These have different sizes"
    size v = case v of { Pixels w h _ -> [w, h]; Spots ps -> [length ps]; _ -> [] }
    froms n = case n of { Each w _ -> [w]; Sum _ _ xs -> concatMap froms xs; _ -> [] }

    middle :: Int -> Int -> Int -> (Double, Double)
    middle w h i = (at (i `mod` w) w, at (i `div` w) h)
      where at a n = (2 * fromIntegral a + 1) / fromIntegral n - 1

    -- The colour at a point. A shape is worked out right there; a grid is the cell the point is in.
    seen v (x, y) = case v of
      Circles cs -> foldl' (zipWith max) blank
        [ map (* k) c | (cx, cy, r, c) <- cs, let k = max 0 (min 1 ((r - sqrt ((x - cx) ^ two + (y - cy) ^ two)) / (0.25 * max 0.001 r))), k > 0 ]
      Pixels w h px | abs x < 1, abs y < 1 -> px Map.! (floor ((y + 1) / 2 * fromIntegral h) * w + floor ((x + 1) / 2 * fromIntegral w))
      _ -> blank
    two = 2 :: Int

    passOn shades w h px = fst (foldl' cell (px, Map.map (map (const 0)) px) [0 .. w * h - 1])
      where
        cell (out, owed) i =
          let want = zipWith (+) (px Map.! i) (owed Map.! i)
              got = [ max 0 (min 1 (fromIntegral (round (v * (shades - 1)) :: Int) / (shades - 1))) | v <- want ]
              off = zipWith (-) want got
              (x, y) = (i `mod` w, i `div` w)
              share m (dx, dy, k) | x + dx >= 0, x + dx < w, y + dy < h = Map.adjust (zipWith (\e o -> o + k * e) off) (i + dy * w + dx) m
                                  | otherwise = m
          in (Map.insert i got out, foldl' share owed [(1, 0, 7 / 16), (-1, 1, 3 / 16), (0, 1, 5 / 16), (1, 1, 1 / 16)])
