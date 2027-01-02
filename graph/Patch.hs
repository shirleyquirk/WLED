{-# LANGUAGE DataKinds, FlexibleContexts, FlexibleInstances, GADTs, MultiParamTypeClasses, NoFieldSelectors, OverloadedRecordDot, RankNTypes, UndecidableInstances #-}
-- | The language patches are written in. Each line of a patch makes a node, and the name it's given is the wire.
-- The kinds of wire are types, so a wire can't go into the wrong kind of socket.
module Patch
  ( -- * Wires
    Number, Grid, Shape, Lights, Colour (..), Point (..)
    -- * Numbers
  , time, knob, wave, quantise, clamp, root, larger, smaller, angle, palette, grey
    -- * Grids: a width, a height, and a colour in each cell
  , cells, fill, nearby, diffuse, draw, trail, loop, lighten, dim
    -- * Shapes: no pixels
  , stamp, circle, away, edge, fading, Overlap (..)
  , figure, Outline (..), Spot (..)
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
  | a ~ Shape => Figure { outline :: Outline, ink :: Spot -> Colour, soft :: Number, overlap :: Overlap }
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

-- | How far from the middle.
away :: Point -> Number
away p = root (p.x * p.x + p.y * p.y)

-- | Solid in the middle, and gone by 1.
edge :: Number -> Number
edge d = clamp 0 1 (4 * (1 - d))

fading :: Colour -> Number -> Colour
fading c k = Colour c.red c.green c.blue (c.cover * k)

-- Outlines -------------------------------------------------------------------------------

-- | Where a shape is, without its colour. Any number in one can come from a grid's cells, which makes one for each cell.
-- Each works out the box it fits in, so nobody has to say how far it goes.
data Outline
  = Line { from, to :: Point }
  | Bezier { from, bend, to :: Point }                 -- ^ leaves towards `bend`, and doesn't go through it
  | Disc { middle :: Point, radius :: Number }
  | Box { middle :: Point, across, up :: Number }      -- ^ how wide and high, from side to side
  | Stroke { width :: Number, path :: Outline }        -- ^ a band along the edge. A line or a bezier is nothing but edge
  | Join Outline Outline                               -- ^ in either
  | Cut Outline Outline                                -- ^ in the first, and not the second
  | Both Outline Outline                               -- ^ in both

-- | What `ink` is told about the place it colours.
data Spot = Spot
  { point :: Point      -- ^ where it is on the canvas
  , along :: Number     -- ^ how far along the line, from 0 to 1. Round a disc or a box, from its right, going up
  , depth :: Number }   -- ^ how far in from the edge. Below 0 is outside

-- | A shape from its outline. Its edge fades out over `soft`.
figure :: Takes (Outline -> (Spot -> Colour) -> Patch Shape) Shape
figure = form Figure { outline = missing "figure needs an outline", ink = const (grey 1), soft = 0.03, overlap = OnTop }
              (\outline ink -> Figure { outline = outline, ink = ink, soft = 0.03, overlap = OnTop })

-- | How deep inside an outline a point is, and how far along.
inOutline :: Outline -> Point -> Spot
inOutline o p = case o of
  Line a b ->
    let (d, q) = (b `minus` a, p `minus` a)
        t = clamp 0 1 ((q.x * d.x + q.y * d.y) / (d.x * d.x + d.y * d.y))
    in Spot p t (negate (away (Point (q.x - t * d.x) (q.y - t * d.y))))
  Bezier a b c ->
    let t = nearest p (a, b, c)
        on f = f a * (1 - t) * (1 - t) + f b * 2 * t * (1 - t) + f c * t * t
    in Spot p t (negate (away (p `minus` Point (on (.x)) (on (.y)))))
  Disc m r -> let q = p `minus` m in Spot p (angle q.x q.y) (r - away q)
  Box m w h ->
    let q = p `minus` m
        (u, v) = (abs q.x - w / 2, abs q.y - h / 2)
    in Spot p (angle q.x q.y) (negate (away (Point (larger 0 u) (larger 0 v)) + smaller 0 (larger u v)))
  Stroke w path -> let s = inOutline path p in s { depth = w / 2 - abs s.depth }
  Join a b ->
    let (s, r) = (inOutline a p, inOutline b p)
        first = 0.5 + 0.5 * signum (s.depth - r.depth)
    in Spot p (r.along + first * (s.along - r.along)) (larger s.depth r.depth)
  Cut a b -> let (s, r) = (inOutline a p, inOutline b p) in s { depth = smaller s.depth (negate r.depth) }
  Both a b -> let (s, r) = (inOutline a p, inOutline b p) in s { depth = smaller s.depth r.depth }

-- | The lowest and highest corners of a box that an outline fits in.
corners :: Outline -> (Point, Point)
corners o = case o of
  Line a b -> (least a b, most a b)
  Bezier a b c -> (least a (least b c), most a (most b c))
  Disc m r -> grown r (m, m)
  Box m w h -> (Point (m.x - w / 2) (m.y - h / 2), Point (m.x + w / 2) (m.y + h / 2))
  Stroke w path -> grown (w / 2) (corners path)
  Join a b -> let { (l, h) = corners a; (l', h') = corners b } in (least l l', most h h')
  Cut a _ -> corners a
  Both a b -> let { (l, h) = corners a; (l', h') = corners b } in (most l l', least h h')
  where
    least a b = Point (smaller a.x b.x) (smaller a.y b.y)
    most a b = Point (larger a.x b.x) (larger a.y b.y)

grown :: Number -> (Point, Point) -> (Point, Point)
grown k (l, h) = (Point (l.x - k) (l.y - k), Point (h.x + k) (h.y + k))

minus :: Point -> Point -> Point
minus a b = Point (a.x - b.x) (a.y - b.y)

smaller :: Number -> Number -> Number
smaller a b = negate (larger (negate a) (negate b))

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
  Stamp at size paint overlap -> Shape <$> node "stamp" (Op.Stamp overlap Round at size size (paint inside))
  Circle at size c overlap -> Shape <$> node "circle" (Op.Stamp overlap Round at size size (c `fading` edge (away inside)))
  Figure o ink soft overlap ->
    let (l, h) = grown (soft / 2) (corners o)
        (m, halfWide, halfHigh) = (Point ((l.x + h.x) / 2) ((l.y + h.y) / 2), (h.x - l.x) / 2, (h.y - l.y) / 2)
        spot = inOutline o (Point (m.x + halfWide * inside.x) (m.y + halfHigh * inside.y))
    in Shape <$> node "figure" (Op.Stamp overlap Square m halfWide halfHigh (ink spot `fading` clamp 0 1 (0.5 + spot.depth / soft)))
  Place -> (\w -> Point (Each w X) (Each w Y)) <$> node "place" Op.Place
  Look from seen -> Lights <$> node "look" (Op.Look from seen)
  Over (Lights a) (Lights b) -> Lights <$> node "over" (Op.Over a b)
  where
    inside = Point (Inside X) (Inside Y)
    square far = [ (i, j) | j <- [-far .. far], i <- [-far .. far] ]
    beside g i j = Colour (Beside g i j Red) (Beside g i j Green) (Beside g i j Blue) 1

node :: String -> Op -> State Nodes Wire
node title op = do
  nodes <- get
  let wire = Map.size nodes
  put $! op `seq` Map.insert wire Node { title = title, op = op } nodes  -- so a missing input is an error here
  pure wire
