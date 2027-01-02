{-# LANGUAGE DuplicateRecordFields, NoFieldSelectors, OverloadedRecordDot #-}
-- | Where a figure is. A path is a curve with no width. A region is the places a figure covers. Neither has a colour.
-- It all comes down to sums that a board has already.
module Region
  ( Path (..), Region (..), Ready (..), ready, pieces, piece, away, smaller
  ) where

import Graph

-- | A curve. Any number in one can come from a grid's cells, which makes one for each cell.
data Path
  = Line { from, to :: Point }
  | Bezier [Point]                                       -- ^ from the first to the last, pulled towards the others on the way
  | Ellipse { centre :: Point, width, height :: Number }  -- ^ from side to side, and from top to bottom

data Region
  = Stroke { width :: Number, path :: Path }             -- ^ a path with a width, and round ends
  | Filled { path :: Path }                              -- ^ what's inside an ellipse. No other path can be filled
  | Box { centre :: Point, width, height :: Number }     -- ^ a filled rectangle
  | Join Region Region                                   -- ^ in either
  | Cut Region Region                                    -- ^ in the first, and not the second
  | Both Region Region                                   -- ^ in both

-- | What's needed to draw a region: how far inside it a place is, below 0 for outside, and a circle that it fits in.
data Ready = Ready { inside :: Point -> Number, centre :: Point, radius :: Number }

-- | Gets a region ready. `hold` keeps a number that's used many times, so that it's written and worked out once.
ready :: Monad m => (Number -> m Number) -> Region -> m Ready
ready hold region = case region of
  Stroke strokeWidth path -> do
    halfWidth <- hold (strokeWidth / 2)
    let
      stroked :: (Point -> Number) -> Point -> Number -> Ready
      stroked distance centre radius =
        Ready { inside = \place -> halfWidth - distance place, centre = centre, radius = radius + halfWidth }
    case path of
      Ellipse centre width height -> pure (stroked (\place -> abs (fromEllipse centre width height place)) centre (larger width height / 2))
      Bezier [] -> errorWithoutStackTrace "Bezier needs some points, and its list is empty"
      Bezier points -> do
        curve <- bezier hold points
        corners <- mapM (curve . Const) [ fromIntegral corner / fromIntegral pieces | corner <- [0 .. pieces] ]
        let centre = halfway (head points) (last points)
        pure (stroked (fromLines (zip corners (drop 1 corners))) centre (foldr1 larger [ away (point `minus` centre) | point <- points ]))
      Line from to -> pure (stroked (fromLines [(from, to)]) (halfway from to) (away (to `minus` from) / 2))
  Filled (Ellipse centre width height) ->
    pure Ready { inside = \place -> negate (fromEllipse centre width height place), centre = centre, radius = larger width height / 2 }
  Filled _ -> errorWithoutStackTrace "Filled needs an Ellipse: no other path can be filled"
  Box centre width height ->
    pure Ready { inside = \place -> negate (fromBox centre width height place), centre = centre, radius = away (Point width height) / 2 }
  Join first second -> combine first second $ \a b -> Ready
    { inside = \place -> larger (a.inside place) (b.inside place)
    , centre = halfway a.centre b.centre
    , radius = away (a.centre `minus` b.centre) / 2 + larger a.radius b.radius }
  Cut first second -> combine first second $ \a b ->
    Ready { inside = \place -> smaller (a.inside place) (negate (b.inside place)), centre = a.centre, radius = a.radius }
  Both first second -> combine first second $ \a b ->
    Ready { inside = \place -> smaller (a.inside place) (b.inside place), centre = a.centre, radius = a.radius }
  where combine first second join = join <$> ready hold first <*> ready hold second

-- | How far outside a box a place is, or below 0 how far inside.
fromBox :: Point -> Number -> Number -> Point -> Number
fromBox centre width height place = away (Point (larger 0 pastSide) (larger 0 pastTop)) + smaller 0 (larger pastSide pastTop)
  where
    offset = place `minus` centre
    (pastSide, pastTop) = (abs offset.x - width / 2, abs offset.y - height / 2)

-- | How far outside an ellipse a place is, or below 0 how far inside. It's exact for a circle. For one three times as wide as
-- it's high, it's within 0.007 at 0.05 from the edge.
fromEllipse :: Point -> Number -> Number -> Point -> Number
fromEllipse centre width height place = (reach + tiny) / (steepness + tiny) * (reach - 1)
  where
    offset = place `minus` centre
    (halfWidth, halfHeight) = (width / 2, height / 2)
    reach = away (Point (offset.x / halfWidth) (offset.y / halfHeight))      -- 1 on the edge
    steepness = away (Point (offset.x / (halfWidth * halfWidth)) (offset.y / (halfHeight * halfHeight)))
    tiny = 0.000001                                                          -- so that the centre counts as inside

-- | How far a place is from the nearest of some lines.
fromLines :: [(Point, Point)] -> Point -> Number
fromLines ends place = root (foldr1 smaller (map squaredDistance ends))
  where
    squaredDistance (from, to) =
      let (along, offset) = (to `minus` from, place `minus` from)
          fraction = clamp 0 1 ((offset.x * along.x + offset.y * along.y) / (along.x * along.x + along.y * along.y))
          (x, y) = (offset.x - fraction * along.x, offset.y - fraction * along.y)
      in x * x + y * y

-- | A bezier is drawn as this many short lines.
pieces :: Int
pieces = 16

-- | If a path is a bezier, one of its short lines, for a number that's -1 to 1 across a grid with a cell for each.
piece :: Monad m => (Number -> m Number) -> Region -> Number -> m (Maybe Region)
piece hold region x = case region of
  Stroke width (Bezier points@(_ : _)) -> do
    curve <- bezier hold points
    let end side = curve (0.5 + 0.5 * x + side * Const (0.5 / fromIntegral pieces))
    Just . Stroke width <$> (Line <$> end (-1) <*> end 1)
  _ -> pure Nothing

-- | A place on a bezier, from 0 to 1. The steps are even in its own sums, not in length.
bezier :: Monad m => (Number -> m Number) -> [Point] -> m (Number -> m Point)
bezier hold points = do
  xs <- mapM hold (powers (map (.x) points))
  ys <- mapM hold (powers (map (.y) points))
  pure $ \x -> do
    t <- hold x
    let on = foldr1 (\c rest -> c + t * rest)
    Point <$> hold (on xs) <*> hold (on ys)
  where
    -- What to multiply 1, t, t times t, and so on by.
    powers ps = [ Const (fromIntegral (choose n j)) * difference (take (j + 1) ps) | j <- [0 .. n] ]
      where n = length ps - 1
    difference ps = case ps of { [p] -> p; _ -> difference (drop 1 ps) - difference (init ps) }
    choose n k = product [n - k + 1 .. n] `div` product [1 .. k] :: Int

halfway :: Point -> Point -> Point
halfway a b = Point ((a.x + b.x) / 2) ((a.y + b.y) / 2)

-- | How far a place is from 0, 0.
away :: Point -> Number
away p = root (p.x * p.x + p.y * p.y)

minus :: Point -> Point -> Point
minus a b = Point (a.x - b.x) (a.y - b.y)

smaller :: Number -> Number -> Number
smaller a b = negate (larger (negate a) (negate b))
