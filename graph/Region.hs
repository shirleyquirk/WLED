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
  | Bezier [Point]                                     -- ^ from the first to the last, pulled towards the others on the way
  | Ellipse { middle :: Point, across, up :: Number }  -- ^ its full width and height. It starts at the right, and goes up
  | Trim { start, end :: Number, path :: Path }        -- ^ part of a path: 0 is where it starts, 1 its end

data Region
  = Stroke { width :: Number, path :: Path }           -- ^ a path with a width, and round ends
  | Filled { path :: Path }                            -- ^ what's inside an ellipse. No other path can be filled
  | Box { middle :: Point, across, up :: Number }      -- ^ how wide and high, from side to side
  | Join Region Region                                 -- ^ in either
  | Cut Region Region                                  -- ^ in the first, and not the second
  | Both Region Region                                 -- ^ in both

-- | What's needed to draw a region: how far inside it a place is, below 0 for outside, and a circle that it fits in.
data Ready = Ready { inside :: Point -> Number, about :: Point, far :: Number }

-- | Gets a region ready. `hold` keeps a number that's used many times, so that it's written and worked out once.
ready :: Monad m => (Number -> m Number) -> Region -> m Ready
ready hold region = case region of
  Stroke w path -> do
    (whole, part) <- untrimmed hold path
    -- Nothing is near a path that's been trimmed to nothing.
    half <- hold (w / 2 - maybe 0 (\(s, e) -> 10 * (1 - signum (e - s))) part)
    (off, about, far) <- case (whole, part) of
      (Ellipse middle across up, Nothing) -> pure (\place -> abs (fromEllipse middle across up place), middle, larger across up / 2)
      (Ellipse middle across up, Just (start, end)) -> do
        -- Angles are measured with the ellipse squashed to a circle, so they're quick to compare.
        let onEdge turn = point (middle.x + across / 2 * wave (turn + 0.25)) (middle.y + up / 2 * wave turn)
        firstEnd <- onEdge start
        lastEnd <- onEdge end
        facing <- point (wave ((start + end) / 2 + 0.25)) (wave ((start + end) / 2))
        widest <- hold (wave ((end - start) / 2 + 0.25))
        let
          toArc place =
            let squashed = Point ((place.x - middle.x) / (across / 2)) ((place.y - middle.y) / (up / 2))
                pastTheEnds = 0.5 - 0.5 * signum (squashed.x * facing.x + squashed.y * facing.y - widest * away squashed)
            in smaller (abs (fromEllipse middle across up place) + 10 * pastTheEnds)
                       (smaller (away (place `minus` firstEnd)) (away (place `minus` lastEnd)))
        pure (toArc, middle, larger across up / 2)
      (Bezier points, _) -> do
        curve <- bezier hold points part
        corners <- mapM (curve . Const) [ fromIntegral i / fromIntegral pieces | i <- [0 .. pieces] ]
        let m = halfway (head points) (last points)
        pure (fromLines (zip corners (drop 1 corners)), m, foldr1 larger [ away (q `minus` m) | q <- points ])
      (Line a b, _) -> pure (fromLines [(a, b)], halfway a b, away (b `minus` a) / 2)
      (Trim {}, _) -> error "untrimmed takes trims away"
    pure Ready { inside = \p -> half - off p, about = about, far = far + half }
  Filled (Ellipse middle across up) ->
    pure Ready { inside = \place -> negate (fromEllipse middle across up place), about = middle, far = larger across up / 2 }
  Filled _ -> errorWithoutStackTrace "Filled needs an Ellipse: no other path can be filled"
  Box m w h ->
    let inside p =
          let q = p `minus` m
              (u, v) = (abs q.x - w / 2, abs q.y - h / 2)
          in negate (away (Point (larger 0 u) (larger 0 v)) + smaller 0 (larger u v))
    in pure Ready { inside = inside, about = m, far = away (Point w h) / 2 }
  Join a b -> both a b $ \s r -> Ready
    { inside = \p -> larger (s.inside p) (r.inside p), about = halfway s.about r.about
    , far = away (s.about `minus` r.about) / 2 + larger s.far r.far }
  Cut a b -> both a b $ \s r -> Ready { inside = \p -> smaller (s.inside p) (negate (r.inside p)), about = s.about, far = s.far }
  Both a b -> both a b $ \s r -> Ready { inside = \p -> smaller (s.inside p) (r.inside p), about = s.about, far = s.far }
  where
    both a b f = f <$> ready hold a <*> ready hold b
    point a b = Point <$> hold a <*> hold b

-- | How far outside an ellipse a place is, or below 0 how far inside. It's exact for a circle. For one three times as wide as
-- it's high, it's within 0.007 at 0.05 from the edge.
fromEllipse :: Point -> Number -> Number -> Point -> Number
fromEllipse middle across up place = (reach + tiny) / (steepness + tiny) * (reach - 1)
  where
    offset = place `minus` middle
    (halfWide, halfHigh) = (across / 2, up / 2)
    reach = away (Point (offset.x / halfWide) (offset.y / halfHigh))         -- 1 on the edge
    steepness = away (Point (offset.x / (halfWide * halfWide)) (offset.y / (halfHigh * halfHigh)))
    tiny = 0.000001                                                          -- so that the middle counts as inside

-- | How far a place is from the nearest of some lines.
fromLines :: [(Point, Point)] -> Point -> Number
fromLines ends p = root (foldr1 smaller (map one ends))
  where
    one (a, b) =
      let (d, q) = (b `minus` a, p `minus` a)
          t = clamp 0 1 ((q.x * d.x + q.y * d.y) / (d.x * d.x + d.y * d.y))
          (u, v) = (q.x - t * d.x, q.y - t * d.y)
      in u * u + v * v

-- | A bezier is drawn as this many short lines.
pieces :: Int
pieces = 16

-- | If a path is a bezier, one of its short lines, for a number that's -1 to 1 across a grid with a cell for each.
piece :: Monad m => (Number -> m Number) -> Region -> Number -> m (Maybe Region)
piece hold region x = case region of
  Stroke w path -> untrimmed hold path >>= \whole -> case whole of
    (Bezier points, part) -> do
      curve <- bezier hold points part
      let end side = curve (0.5 + 0.5 * x + side * Const (0.5 / fromIntegral pieces))
      line <- Line <$> end (-1) <*> end 1
      pure (Just (Stroke w (maybe line (\(s, e) -> Trim 0 (signum (e - s)) line) part)))
    _ -> pure Nothing
  _ -> pure Nothing

-- | The path that's trimmed, and the part of it that's left. A line comes back shorter. A part of an ellipse can go past its
-- start.
untrimmed :: Monad m => (Number -> m Number) -> Path -> m (Path, Maybe (Number, Number))
untrimmed hold path = case path of
  Trim s e inner -> untrimmed hold inner >>= \(whole, before) -> do
    low <- hold (limited whole before (smaller s e))
    high <- hold (case (whole, before) of
      (Ellipse {}, Nothing) -> low + smaller 1 (abs (e - s))
      _ -> clamp 0 1 (larger s e))
    left <- case before of
      Nothing -> pure (low, high)
      Just (u, v) -> (,) <$> hold (u + low * (v - u)) <*> hold (u + high * (v - u))
    case whole of
      Line a b -> do
        shorter <- Line <$> held (between a b low) <*> held (between a b high)
        pure (shorter, Just left)
      _ -> pure (whole, Just left)
  Bezier [] -> errorWithoutStackTrace "Bezier needs some points, and its list is empty"
  _ -> pure (path, Nothing)
  where
    limited whole before = case (whole, before) of { (Ellipse {}, Nothing) -> id; _ -> clamp 0 1 }
    held p = Point <$> hold p.x <*> hold p.y

-- | A place on a bezier, or on the part of it that's left, from 0 to 1. The steps are even in its own sums, not in length.
bezier :: Monad m => (Number -> m Number) -> [Point] -> Maybe (Number, Number) -> m (Number -> m Point)
bezier hold points part = do
  across <- mapM hold (powers (map (.x) points))
  up <- mapM hold (powers (map (.y) points))
  pure $ \x -> do
    t <- hold (maybe x (\(s, e) -> s + x * (e - s)) part)
    let on = foldr1 (\c rest -> c + t * rest)
    Point <$> hold (on across) <*> hold (on up)
  where
    -- What to multiply 1, t, t times t, and so on by.
    powers ps = [ Const (fromIntegral (choose n j)) * difference (take (j + 1) ps) | j <- [0 .. n] ]
      where n = length ps - 1
    difference ps = case ps of { [p] -> p; _ -> difference (drop 1 ps) - difference (init ps) }
    choose n k = product [n - k + 1 .. n] `div` product [1 .. k] :: Int

between :: Point -> Point -> Number -> Point
between a b t = Point (a.x + t * (b.x - a.x)) (a.y + t * (b.y - a.y))

halfway :: Point -> Point -> Point
halfway a b = Point ((a.x + b.x) / 2) ((a.y + b.y) / 2)

-- | How far from the middle.
away :: Point -> Number
away p = root (p.x * p.x + p.y * p.y)

minus :: Point -> Point -> Point
minus a b = Point (a.x - b.x) (a.y - b.y)

smaller :: Number -> Number -> Number
smaller a b = negate (larger (negate a) (negate b))
