{-# LANGUAGE NoFieldSelectors, OverloadedRecordDot #-}
-- | What a graph looks like, worked out the slow, plain way. A player for the board has to agree with this.
module Meaning
  ( run, How (..), Knobs, Value (..)
    -- * How much work it is
  , Work (..), work, worst
  ) where

import Data.List (foldl')
import Data.Map.Lazy (Map)
import qualified Data.Map.Lazy as Map
import qualified Data.Set as Set

import Graph

type Rgba = [Double]
type Knobs = Map String Double

-- | Both give the same picture. `TryAll` tries every circle at every light. `OnlyNear` tries those that could reach.
data How = TryAll | OnlyNear

data Value
  = Pixels Int Int (Map Int Rgba)
  | Stamps Overlap (Maybe Near) (Map Int (Double, Double, Double, (Double, Double) -> Rgba))
  | Spots [(Double, Double)]
  | Lit [Rgba]
  -- | A kept number, its lowest and highest, whether it changes across a stamp, and what it is for each cell.
  | Numbers Number Range Bool (Map Int ((Double, Double) -> Double))

-- | Circles that sit on the cells of a grid this size, none wider than this.
data Near = Near Int Int Double

-- | Every node's value on each tick, for lights at these places. Cells are worked out when something looks at them.
run :: How -> Knobs -> Nodes -> [(Double, Double)] -> [Double] -> [Map Wire Value]
run how knobs nodes places = drop 1 . scanl tick Map.empty
  where
    tick before t = foldl' (\now (w, n) -> Map.insert w (value before now t n.op) now) Map.empty (Map.toAscList nodes)
    blank = [0, 0, 0, 0]

    value before now t o = case o of
      Cells w h -> Pixels w h (Map.fromList [ (i, blank) | i <- [0 .. w * h - 1] ])
      Before w h g -> Map.findWithDefault (Pixels w h (Map.fromList [ (i, blank) | i <- [0 .. w * h - 1] ])) g before
      Fill g c | Pixels w h px <- now Map.! g -> Pixels w h (Map.fromList [ (i, rgba now t c i) | i <- Map.keys px ])
      Dim k g | Pixels w h px <- now Map.! g -> Pixels w h (Map.mapWithKey (\i -> map (* number now t i k)) px)
      Lighten a b | Pixels w h p <- now Map.! a, Pixels w' h' q <- now Map.! b ->
        if (w, h) /= (w', h') then error "these grids aren't the same size: draw one again" else Pixels w h (Map.unionWith (zipWith max) p q)
      Diffuse shades g | Pixels w h px <- now Map.! g -> Pixels w h (passOn shades w h px)
      Keep n -> Numbers n (ranged now (Just t) n) (moves now n) (Map.fromList [ (i, keeping now n (\p -> numberAt p now t i n)) | i <- [0 .. count now [n] - 1] ])
      Stamp overlap (Point x y) r c ->
        Stamps overlap (near how (Point (opened now x) (opened now y)) (snd (ranged now (Just t) r)) (sizeOf now))
          (Map.fromList [ (i, (number now t i x, number now t i y, number now t i r, \p -> rgbaAt p now t c i)) | i <- [0 .. count now [x, y, r, c.red, c.green, c.blue, c.cover] - 1] ])
      Draw w h s -> Pixels w h (Map.fromList [ (i, seen (now Map.! s) (middle w h i)) | i <- [0 .. w * h - 1] ])
      Place -> Spots places
      Look (Point x y) s -> Lit [ seen (now Map.! s) (number now t i x, number now t i y) | i <- [0 .. length places - 1] ]
      Over a b | Lit p <- now Map.! a, Lit q <- now Map.! b -> Lit (zipWith (\u v -> zipWith (\c d -> c + d * (1 - last u)) u v) p q)
      _ -> error "a wire of the wrong kind: the types stop this"

    ranged now = range knobs (\w -> case now Map.! w of { Numbers _ r _ _ -> r; _ -> anything })
    opened now n = case n of { Kept w _ | Numbers whole _ _ _ <- now Map.! w -> whole; _ -> n }

    -- A number that's the same all over a stamp is worked out once.
    keeping now n f | moves now n = f
                    | otherwise = let v = f (0, 0) in const v
    moves now n = case n of
      Inside _ -> True
      Sum _ ns -> any (moves now) ns
      Kept w _ | Numbers _ _ m _ <- now Map.! w -> m
      _ -> False

    rgba = rgbaAt (0, 0)
    rgbaAt p now t (Colour r g b a) i = let k = numberAt p now t i a in [ numberAt p now t i c * k | c <- [r, g, b] ] ++ [k]

    number = numberAt (0, 0)
    numberAt p now t i n = case n of
      Const v -> v
      Time -> t
      Knob name v _ -> Map.findWithDefault v name knobs
      Sum rule xs -> exactly rule (map (numberAt p now t i) xs)
      Kept w from | Numbers _ _ _ each <- now Map.! w -> (each Map.! (if null from then 0 else i)) p
      Kept {} -> error "only a number is kept"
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
    count now ns = case Map.toList (Map.fromList [ (w, size (now Map.! w)) | w <- concatMap sources ns ]) of
      [] -> 1
      sizes | all ((== snd (head sizes)) . snd) sizes -> product (snd (head sizes))
            | otherwise -> error "a circle for each cell of which grid? These have different sizes"
    size v = case v of { Pixels w h _ -> [w, h]; Spots ps -> [length ps]; _ -> [] }
    sizeOf now w = case now Map.! w of { Pixels wide high _ -> Just (wide, high); _ -> Nothing }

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
range :: Knobs -> (Wire -> Range) -> Maybe Double -> Number -> Range
range knobs kept now n = case n of
  Const v -> (v, v)
  Time -> maybe anything (\t -> (t, t)) now
  Knob name v ends -> maybe ends (const (let a = Map.findWithDefault v name knobs in (a, a))) now
  Inside _ -> (-1, 1)
  Beside _ _ _ _ -> (0, 1)
  Each _ field | field `elem` [X, Y] -> (-1, 1)
               | otherwise -> (0, 1)
  Sum rule xs -> within rule (map (range knobs kept now) xs)
  Kept w _ -> kept w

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
worst :: Nodes -> [(Wire, Double)]
worst nodes = [ (w, snd (widest r)) | (w, Node _ (Stamp _ _ r _)) <- Map.toList nodes ]
  where widest = range Map.empty (\w -> Map.findWithDefault anything w ranges) Nothing
        ranges = Map.fromDistinctAscList [ (w, widest n) | (w, Node _ (Keep n)) <- Map.toAscList nodes ]
