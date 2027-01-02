{-# LANGUAGE DataKinds, DuplicateRecordFields, FlexibleContexts, FlexibleInstances, GADTs, MultiParamTypeClasses, NoFieldSelectors, OverloadedRecordDot, RankNTypes, UndecidableInstances #-}
-- | The language patches are written in. Each line of a patch makes a node, and the name it's given is the wire.
-- The kinds of wire are types, so a wire can't go into the wrong kind of socket.
module Patch
  ( -- * Wires
    Number, Grid, Shape, Lights, Colour (..), Point (..)
    -- * Numbers
  , time, knob, wave, quantise, clamp, root, larger, smaller, palette, grey
    -- * Grids: a width, a height, and a colour in each cell
  , cells, fill, nearby, diffuse, draw, trail, loop, lighten, dim
    -- * Shapes: no pixels
  , stamp, circle, away, edge, fading, Overlap (..)
  , figure, painted, Path (..), Region (..)
    -- * Lights
  , place, turned, look, over
    -- * Building the graph
  , Patch (..), build
  ) where

import Control.Monad.State.Strict (State, get, modify, put, runState)
import qualified Data.Map.Lazy as Map
import GHC.Records (HasField (..))

import Graph hiding (Op (..))
import Graph (Op)
import qualified Graph as Op (Op (..))
import Region (Path (..), Ready (..), Region (..), away, smaller)
import qualified Region

newtype Grid = Grid Wire
newtype Shape = Shape Wire
newtype Lights = Lights Wire

-- | A recipe for part of a graph, ending in a wire. A node is a record of its inputs, so an input can be given by name.
-- Nodes share a field where they share an input's name.
data Patch a
  = Done a
  | forall b. Then (Patch b) (b -> Patch a)
  | a ~ Grid => Cells { wide, high :: Int }
  | a ~ Grid => Fill { grid :: Grid, colour :: Colour }
  | a ~ Grid => Nearby { grid :: Grid, reach :: Int, mix :: [Colour] -> Colour }
  | a ~ Grid => Diffuse { grid :: Grid, levels :: Int }
  | a ~ Grid => Draw { shape :: Shape, wide, high :: Int }
  | a ~ Grid => Trail { shape :: Shape, feedback :: Number, wide, high :: Int }
  | a ~ Grid => Loop Int Int (Grid -> Patch Grid)
  | a ~ Grid => Lighten Grid Grid
  | a ~ Grid => Dim Number Grid
  | a ~ Shape => Stamp { at :: Point, size :: Number, paint :: Point -> Colour, overlap :: Overlap }
  | a ~ Shape => Circle { at :: Point, size :: Number, colour :: Colour, overlap :: Overlap }
  | a ~ Shape => Figure { region :: Region, colour :: Colour, feather :: Number, overlap :: Overlap }
  | a ~ Shape => Painted { region :: Region, paint :: Point -> Colour, feather :: Number, overlap :: Overlap }
  | a ~ Point => Place
  | a ~ Lights => Look Point Wire
  | a ~ Lights => Over Lights Lights

instance Functor Patch where fmap f p = p >>= Done . f
instance Applicative Patch where { pure = Done; f <*> p = f >>= \g -> fmap g p }
instance Monad Patch where (>>=) = Then

-- By name or by position -----------------------------------------------------------------

-- | A node called @f@ when inputs follow it, and a record of defaults when curly brackets or nothing does.
class Form f a r where form :: Patch a -> f -> r
instance a ~ b => Form f a (Patch b) where form defaults _ = defaults
instance f ~ (i -> r) => Form f a (i -> r) where form _ f = f

type Takes f a = forall r. Form f a r => r

-- | Stands in for an input with no sensible default.
missing :: String -> a
missing what = errorWithoutStackTrace (what ++ ", and it wasn't given one")

-- Grids ----------------------------------------------------------------------------------

-- What a grid offers after a dot. Each is one value for every cell.
instance HasField "position" Grid Point where getField (Grid g) = Point (Each g X) (Each g Y)
instance HasField "colour" Grid Colour where getField (Grid g) = Colour (Each g Red) (Each g Green) (Each g Blue) 1
instance HasField "bright" Grid Number where getField g = let c = g.colour in larger c.red (larger c.green c.blue)

-- | An empty grid.
cells :: Takes (Int -> Int -> Patch Grid) Grid
cells = form Cells { wide = 12, high = 12 } Cells

-- | A new colour for each cell.
fill :: Takes (Grid -> Colour -> Patch Grid) Grid
fill = form Fill { grid = missing "fill needs a grid", colour = black } Fill

-- | Each cell from the cells round it, up to so many away. They're all your function gets, so it can't look further.
-- The first one is the cell itself. Off the edge is black.
nearby :: Takes (Grid -> Int -> ([Colour] -> Colour) -> Patch Grid) Grid
nearby = form Nearby { grid = missing "nearby needs a grid", reach = 1, mix = head } Nearby

-- | Fewer shades, with what's left over passed on to the cells after it.
diffuse :: Takes (Grid -> Int -> Patch Grid) Grid
diffuse = form Diffuse { grid = missing "diffuse needs a grid", levels = 2 } Diffuse

-- | Shapes have no pixels until they're drawn.
draw :: Takes (Shape -> Int -> Int -> Patch Grid) Grid
draw = form Draw { shape = missing "draw needs a shape", wide = 24, high = 24 } Draw

-- | Reverb for light: what's drawn, on top of what was there before, fading.
trail :: Takes (Shape -> Number -> Int -> Int -> Patch Grid) Grid
trail = form Trail { shape = missing "trail needs a shape", feedback = 0.9, wide = 24, high = 24 } Trail

-- | Feedback, on a grid so many cells wide and high. Your function gets what the result was on the last tick.
loop :: Int -> Int -> (Grid -> Patch Grid) -> Patch Grid
loop = Loop

-- | The brighter of the two, cell by cell. Both must be the same size.
lighten :: Grid -> Grid -> Patch Grid
lighten = Lighten

dim :: Number -> Grid -> Patch Grid
dim = Dim

black :: Colour
black = grey 0

grey :: Number -> Colour
grey v = Colour v v v 1

-- Shapes ---------------------------------------------------------------------------------

-- | Any shape. Say where its middle is, how big it is, and its colour at each place inside it. That place is all your
-- function gets, from -1 to 1 each way, and nothing shows more than 1 from the middle. So however strange the shape is,
-- its size is known. If any number comes from a grid's cells, that's a stamp for each cell.
stamp :: Takes (Point -> Number -> (Point -> Colour) -> Patch Shape) Shape
stamp = form Stamp { at = Point 0 0, size = 0.2, paint = const (grey 1), overlap = OnTop }
             (\at size paint -> Stamp { at = at, size = size, paint = paint, overlap = OnTop })

-- | A stamp with a soft edge.
circle :: Takes (Point -> Number -> Colour -> Patch Shape) Shape
circle = form Circle { at = Point 0 0, size = 0.2, colour = grey 1, overlap = OnTop }
              (\at size colour -> Circle { at = at, size = size, colour = colour, overlap = OnTop })

-- | Solid in the middle, and gone by 1.
edge :: Number -> Number
edge d = clamp 0 1 (4 * (1 - d))

fading :: Colour -> Number -> Colour
fading c k = Colour c.red c.green c.blue (c.cover * k)

-- | A region in one colour. Its edge is hard, unless you give it a `feather`: how wide a band the edge fades out over.
figure :: Takes (Region -> Colour -> Patch Shape) Shape
figure = form Figure { region = missing "figure needs a region", colour = grey 1, feather = 0, overlap = OnTop }
              (\region colour -> Figure { region = region, colour = colour, feather = 0, overlap = OnTop })

-- | A region with a colour for each place in it. Your function gets the place on the canvas.
painted :: Takes (Region -> (Point -> Colour) -> Patch Shape) Shape
painted = form Painted { region = missing "painted needs a region", paint = const (grey 1), feather = 0, overlap = OnTop }
               (\region paint -> Painted { region = region, paint = paint, feather = 0, overlap = OnTop })

-- Lights ---------------------------------------------------------------------------------

-- | Where each light is, from above.
place :: Patch Point
place = Place

turned :: Number -> Point -> Point
turned a p = Point (p.x * c - p.y * s) (p.x * s + p.y * c)
  where { s = wave a; c = wave (a + 0.25) }

-- | What a light can look at: a grid, or a shape that was never drawn.
class Seen a where wire :: a -> Wire
instance Seen Grid where wire (Grid g) = g
instance Seen Shape where wire (Shape s) = s

-- | The colour each light sees at a point.
look :: Seen a => Point -> a -> Patch Lights
look from seen = Look from (wire seen)

over :: Lights -> Lights -> Patch Lights
over = Over

-- Building the graph ---------------------------------------------------------------------

-- | The nodes a patch makes, and which one is its output.
build :: Patch Lights -> (Wire, Nodes)
build p = let (Lights out, nodes) = runState (make p) Map.empty in (out, nodes)

make :: Patch a -> State Nodes a
make p = case p of
  Done a -> pure a
  Then first rest -> make first >>= make . rest
  Cells w h -> Grid <$> node "cells" (Op.Cells w h)
  Fill (Grid g) c -> Grid <$> node "fill" (Op.Fill g c)
  Nearby (Grid g) far f -> Grid <$> node "nearby" (Op.Fill g (f [ beside g i j | (i, j) <- (0, 0) : filter (/= (0, 0)) (square far) ]))
  Diffuse (Grid g) shades -> Grid <$> node "diffuse" (Op.Diffuse (fromIntegral shades) g)
  Draw (Shape s) w h -> Grid <$> node "draw" (Op.Draw w h s)
  Trail s k w h -> make $ do
    now <- draw s w h
    loop w h $ \before -> dim k before >>= lighten now
  Loop w h body -> do
    memory <- node "memory" (Op.Before w h 0)
    Grid out <- make (body (Grid memory))
    modify (Map.insert memory (Node "memory" (Op.Before w h out)))
    pure (Grid out)
  Lighten (Grid a) (Grid b) -> Grid <$> node "lighten" (Op.Lighten a b)
  Dim k (Grid g) -> Grid <$> node "dim" (Op.Dim k g)
  Stamp at size paint overlap -> Shape <$> node "stamp" (Op.Stamp overlap at size (paint inside))
  Circle at size c overlap -> Shape <$> node "circle" (Op.Stamp overlap at size (c `fading` edge (away inside)))
  Figure region c soft overlap -> make (Painted region (const c) soft overlap)
  Painted region paint soft overlap -> do
    row <- node "cells" (Op.Cells Region.pieces 1)
    line <- Region.piece hold region (Each row X)
    r <- Region.ready hold region
    let ink = paint inside
    case line of
      -- One curve on its own is a row of short lines, each a stamp. The brightest wins, so see-through ones don't add up.
      Just short | all (null . sources) [r.centre.x, r.centre.y, r.radius, soft, ink.red, ink.green, ink.blue, ink.cover] ->
        make (Painted short paint soft Brightest)
      _ -> do
        m <- Point <$> hold r.centre.x <*> hold r.centre.y
        size <- hold (r.radius + soft / 2)
        let p = Point (m.x + size * inside.x) (m.y + size * inside.y)
        Shape <$> node "figure" (Op.Stamp overlap m size (paint p `fading` clamp 0 1 (0.5 + r.inside p / larger 0.001 soft)))
  Place -> (\w -> Point (Each w X) (Each w Y)) <$> node "place" Op.Place
  Look from seen -> Lights <$> node "look" (Op.Look from seen)
  Over (Lights a) (Lights b) -> Lights <$> node "over" (Op.Over a b)
  where
    inside = Point (Inside X) (Inside Y)
    square far = [ (i, j) | j <- [-far .. far], i <- [-far .. far] ]
    beside g i j = Colour (Beside g i j Red) (Beside g i j Green) (Beside g i j Blue) 1

-- | Makes a number a node, so that it's written and worked out once however often it's used.
hold :: Number -> State Nodes Number
hold n = case n of
  Sum _ _ -> (\w -> Kept w (sources n)) <$> node "number" (Op.Keep n)
  _ -> pure n

node :: String -> Op -> State Nodes Wire
node title op = do
  nodes <- get
  let wire = Map.size nodes
  put $! op `seq` Map.insert wire Node { title = title, op = op } nodes  -- so a missing input is an error here
  pure wire
