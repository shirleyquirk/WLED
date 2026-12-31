-- | A patch is a graph. Each line of a patch makes a node, and the name it's given is the wire.
-- The kinds of wire are types, so a wire can't go into the wrong kind of socket.
--
-- A sketch to argue about the shape of the thing. Slow on purpose, and not in the style of haskell/STYLE.md yet.
module Graph
  ( -- * Wires
    Number, Grid, Shape, Lights, Colour (..), Point (..)
    -- * Numbers
  , time, knob, wave, quantise, clamp, root, palette
    -- * Grids: a width, a height, and a colour in each cell
  , cells, position, colour, bright, fill, nearby, diffuse, draw, trail, loop, lighten, dim
    -- * Shapes: no pixels
  , stamp, circle, away, fading, Overlap (..)
    -- * Lights
  , place, turned, look, over
    -- * Running it
  , Patch, Node (..), Op (..), Wire, Value (..), build, run, Knobs, How (..)
    -- * How much work it is
  , Work (..), work, worst
  ) where

import Control.Monad.State.Strict
import qualified Data.Map.Lazy as Map
import Data.Map.Lazy (Map)
import Data.List (foldl')
import qualified Data.Set as Set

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
data Point = Point Number Number

data Op
  = Cells Int Int
  | Fill Wire Colour
  | Diffuse Double Wire
  | Stamp Overlap Point Number Colour
  | Draw Int Int Wire
  | Before Int Int Wire            -- ^ what a grid was on the last tick: the only way to make a loop
  | Lighten Wire Wire
  | Dim Number Wire
  | Place
  | Look Point Wire
  | Over Wire Wire

-- | Where stamps overlap: the brightest wins, or later ones lie on top of earlier ones.
data Overlap = Brightest | OnTop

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

-- Nodes -------------------------------------------------------------------------

cells :: Int -> Int -> Patch Grid
cells w h = Grid <$> node "cells" (Cells w h)

-- | Where the middle of each cell is, from -1 to 1.
position :: Grid -> Point
position (Grid g) = Point (Each g X) (Each g Y)

colour :: Grid -> Colour
colour (Grid g) = Colour (Each g Red) (Each g Green) (Each g Blue) 1

bright :: Grid -> Number
bright g = Sum (Rule maximum (\rs -> (maximum (map fst rs), maximum (map snd rs)))) [red c, green c, blue c] where c = colour g

fill :: Grid -> Colour -> Patch Grid
fill (Grid g) c = Grid <$> node "fill" (Fill g c)

-- | Fewer shades, with what's left over passed on to the cells after it.
diffuse :: Int -> Grid -> Patch Grid
diffuse shades (Grid g) = Grid <$> node "diffuse" (Diffuse (fromIntegral shades) g)

-- | Any shape. Say where its middle is, how big it is, and its colour at each place inside it. That place is all your
-- function gets, from -1 to 1 each way, and nothing shows more than 1 from the middle. So however strange the shape is,
-- its size is known. If any number comes from a grid's cells, that's a stamp for each cell.
stamp :: Overlap -> Point -> Number -> (Point -> Colour) -> Patch Shape
stamp overlap at size paint = Shape <$> node "stamp" (Stamp overlap at size (paint (Point (Inside X) (Inside Y))))

circle :: Overlap -> Point -> Number -> Colour -> Patch Shape
circle overlap at radius c = stamp overlap at radius (\p -> c `fading` clamp 0 1 (4 * (1 - away p)))

-- | How far from the middle.
away :: Point -> Number
away (Point x y) = root (x * x + y * y)

fading :: Colour -> Number -> Colour
fading c k = c { cover = cover c * k }

-- | Each cell from the cells round it, up to so many away. They're all your function gets, so it can't look further.
-- The first one is the cell itself. Off the edge is black.
nearby :: Int -> Grid -> ([Colour] -> Colour) -> Patch Grid
nearby far (Grid g) mix = Grid <$> node "nearby" (Fill g (mix [ at x y | (x, y) <- (0, 0) : filter (/= (0, 0)) square ]))
  where square = [ (x, y) | y <- [-far .. far], x <- [-far .. far] ]
        at x y = Colour (Beside g x y Red) (Beside g x y Green) (Beside g x y Blue) 1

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

-- What a graph means ------------------------------------------------------------------

type Rgba = [Double]
type Knobs = Map String Double

-- | Both give the same picture. `TryAll` tries every circle at every light. `OnlyNear` tries those that could reach.
data How = TryAll | OnlyNear

data Value
  = Pixels Int Int (Map Int Rgba)
  | Stamps Overlap (Maybe Near) (Map Int (Double, Double, Double, (Double, Double) -> Rgba))
  | Spots [(Double, Double)]
  | Lit [Rgba]

-- | Circles that sit on the cells of a grid this size, none wider than this.
data Near = Near Int Int Double

-- | Every node's value on each tick, for lights at these places. Cells are worked out when something looks at them.
run :: How -> Knobs -> Map Wire Node -> [(Double, Double)] -> [Double] -> [Map Wire Value]
run how knobs nodes places = drop 1 . scanl tick Map.empty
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
      Stamp overlap at@(Point x y) r c ->
        Stamps overlap (near how at (snd (range knobs (Just t) r)) (sizeOf now))
          (Map.fromList [ (i, (number now t i x, number now t i y, number now t i r, \p -> rgbaAt p now t c i)) | i <- [0 .. count now [x, y, r, red c, green c, blue c, cover c] - 1] ])
      Draw w h s -> Pixels w h (Map.fromList [ (i, seen (now Map.! s) (middle w h i)) | i <- [0 .. w * h - 1] ])
      Place -> Spots places
      Look (Point x y) s -> Lit [ seen (now Map.! s) (number now t i x, number now t i y) | i <- [0 .. length places - 1] ]
      Over a b | Lit p <- now Map.! a, Lit q <- now Map.! b -> Lit (zipWith (\u v -> zipWith (\c d -> c + d * (1 - last u)) u v) p q)
      _ -> error "a wire of the wrong kind: the types stop this"

    rgba = rgbaAt (0, 0)
    rgbaAt p now t (Colour r g b a) i = let k = numberAt p now t i a in [ numberAt p now t i c * k | c <- [r, g, b] ] ++ [k]

    number = numberAt (0, 0)
    numberAt p now t i n = case n of
      Const v -> v
      Time -> t
      Knob name v _ -> Map.findWithDefault v name knobs
      Sum rule xs -> exactly rule (map (numberAt p now t i) xs)
      Inside field -> if field == X then fst p else snd p
      Beside w dx dy field | Pixels wide high _ <- now Map.! w ->
        let (x, y) = (i `mod` wide + dx, i `div` wide + dy)
        in if x < 0 || y < 0 || x >= wide || y >= high then 0 else numberAt p now t (y * wide + x) (Each w field)
      Beside {} -> error "only a grid has neighbours"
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
    sizeOf now w = case now Map.! w of { Pixels wide high _ -> Just (wide, high); _ -> Nothing }
    froms n = case n of { Each w _ -> [w]; Beside w _ _ _ -> [w]; Sum _ xs -> concatMap froms xs; _ -> [] }

    -- The colour at a point. A shape is worked out right there; a grid is the cell the point is in.
    seen v at@(x, y) = case v of
      Stamps overlap where' cs -> foldl' (join overlap) blank
        [ paint inside | i <- maybe (Map.keys cs) (`reaching` at) where', let (cx, cy, r, paint) = cs Map.! i, r > 0
                       , let inside = ((x - cx) / r, (y - cy) / r), fst inside ^ two + snd inside ^ two < 1 ]
      Pixels w h px | abs x < 1, abs y < 1 -> px Map.! (floor ((y + 1) / 2 * fromIntegral h) * w + floor ((x + 1) / 2 * fromIntegral w))
      _ -> blank
    join Brightest under new = zipWith max under new
    join OnTop under new = zipWith (\u n -> n + u * (1 - last new)) under new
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

middle :: Int -> Int -> Int -> (Double, Double)
middle w h i = (at (i `mod` w) w, at (i `div` w) h)
  where at a n = (2 * fromIntegral a + 1) / fromIntegral n - 1

-- Working backwards from the lights ----------------------------------------------------

-- | The lowest and highest a number can be. With a time, knobs are where they are now; without, anywhere they go.
range :: Knobs -> Maybe Double -> Number -> Range
range knobs now n = case n of
  Const v -> (v, v)
  Time -> maybe anything (\t -> (t, t)) now
  Knob name v ends -> maybe ends (const (let a = Map.findWithDefault v name knobs in (a, a))) now
  Inside _ -> (-1, 1)
  Beside _ _ _ _ -> (0, 1)
  Each _ field | field `elem` [X, Y] -> (-1, 1)
               | otherwise -> (0, 1)
  Sum rule xs -> within rule (map (range knobs now) xs)

-- | Circles can be found from a light if they sit on a grid's cells and there's a limit to how wide they get.
near :: How -> Point -> Double -> (Wire -> Maybe (Int, Int)) -> Maybe Near
near OnlyNear (Point (Each g X) (Each g' Y)) widest sizeOf
  | g == g', Just (w, h) <- sizeOf g, not (isInfinite widest) = Just (Near w h widest)
near _ _ _ _ = Nothing

-- | The cells whose circles could reach a point, in the order they're drawn.
reaching :: Near -> (Double, Double) -> [Int]
reaching (Near w h r) (x, y) = [ j * w + i | j <- along y h, i <- along x w ]
  where along a n = [ max 0 (ceiling (cell (a - r) n)) .. min (n - 1) (floor (cell (a + r) n)) ] :: [Int]
        cell a n = (a + 1) / 2 * fromIntegral n - 0.5

-- | What it took to colour the lights once.
data Work = Work
  { circlesTried :: Int      -- ^ one light looking at one circle
  , cellsAsked :: Int        -- ^ different cells that some light wanted
  , cellsThere :: Int }

work :: [(Double, Double)] -> Value -> Work
work points v = case v of
  Stamps _ where' cs -> let tried = [ maybe (Map.keys cs) (`reaching` at) where' | at <- points ]
                         in Work (sum (map length tried)) (Set.size (Set.fromList (concat tried))) (Map.size cs)
  _ -> Work 0 0 0

-- | The widest each stamp node can ever get, wherever its knobs go: known before the patch runs.
worst :: Map Wire Node -> [(Wire, Double)]
worst nodes = [ (w, snd (range Map.empty Nothing r)) | (w, Node _ (Stamp _ _ r _)) <- Map.toList nodes ]
