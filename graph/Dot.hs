{-# LANGUAGE GADTs, OverloadedRecordDot, DataKinds, FlexibleInstances, MultiParamTypeClasses #-}
-- | Reading part of a value with a dot: `cell.colour`, beside a node whose input is also called `colour`.
-- Try it with `runghc Dot.hs`.
module Main where

import GHC.Records (HasField (..))

type Number = Double
data Point = Point { x :: Number, y :: Number } deriving Show
data Colour = Colour { red :: Number, green :: Number, blue :: Number } deriving Show
data Grid = Grid Point Colour
data Shape = Shape

-- What a grid offers after a dot. None of these is stored: each is worked out.
instance HasField "position" Grid Point where getField (Grid p _) = p
instance HasField "colour" Grid Colour where getField (Grid _ c) = c
instance HasField "bright" Grid Number where getField g = max g.colour.red (max g.colour.green g.colour.blue)
instance HasField "dimmed" Colour (Number -> Colour) where getField c k = Colour (k * c.red) (k * c.green) (k * c.blue)

data Patch a = a ~ Shape => Circle { at :: Point, size :: Number, colour :: Colour }

circle :: Patch Shape
circle = Circle { at = Point 0 0, size = 1, colour = Colour 1 1 1 }

spots :: Grid -> Patch Shape
spots picture = circle { at = picture.position
                       , size = 0.1 * (0.3 + picture.bright)
                       , colour = picture.colour.dimmed 0.5 }

main :: IO ()
main = do
  let Circle p s c = spots (Grid (Point 1 2) (Colour 0.2 0.5 0.1))
  print (p, s, c)
  print ((negate . abs) p.x)
