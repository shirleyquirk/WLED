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
  | Bezier { from, bend, to :: Point }                 -- ^ leaves towards `bend`, and doesn't go through it
  | Round { middle :: Point, radius :: Number }        -- ^ from the right, going up
  | Trim { start, end :: Number, path :: Path }        -- ^ part of a path, by its length: 0 is where it starts, 1 its end

data Region
  = Stroke { width :: Number, path :: Path }           -- ^ a path with a width, and round ends
  | Disc { middle :: Point, radius :: Number }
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
      (Round m r, Nothing) -> pure (\p -> abs (away (p `minus` m) - r), m, r)
      (Round m r, Just (s, e)) -> do
        ends <- mapM (\t -> point (r * wave (t + 0.25)) (r * wave t)) [s, e]
        facing <- point (wave ((s + e) / 2 + 0.25)) (wave ((s + e) / 2))
        open <- hold (wave ((e - s) / 2 + 0.25))
        let off p =
              let q = p `minus` m
                  beyond = 0.5 - 0.5 * signum (q.x * facing.x + q.y * facing.y - open * away q)
              in foldr smaller (abs (away q - r) + 10 * beyond) [ away (q `minus` c) | c <- ends ]
        pure (off, m, r)
      (Bezier a b c, _) -> do
        corners <- mapM (held . bezier a b c . Const) [ fromIntegral i / fromIntegral pieces | i <- [0 .. pieces] ]
        let m = halfway a c
        pure (fromLines (zip corners (drop 1 corners)), m, larger (away (c `minus` a) / 2) (away (b `minus` m)))
      (Line a b, _) -> pure (fromLines [(a, b)], halfway a b, away (b `minus` a) / 2)
      (Trim {}, _) -> error "untrimmed takes trims away"
    pure Ready { inside = \p -> half - off p, about = about, far = far + half }
  Disc m r -> pure Ready { inside = \p -> r - away (p `minus` m), about = m, far = r }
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
    held p = point p.x p.y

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
    (Bezier a b c, part) -> do
      let end side = let q = bezier a b c (0.5 + 0.5 * x + side * Const (0.5 / fromIntegral pieces)) in Point <$> hold q.x <*> hold q.y
      line <- Line <$> end (-1) <*> end 1
      pure (Just (Stroke w (maybe line (\(s, e) -> Trim 0 (signum (e - s)) line) part)))
    _ -> pure Nothing
  _ -> pure Nothing

-- | A path with no trim. A part of a line or a bezier is a shorter one. What's left of any path comes too, from 0 to 1, but
-- a part of a circle can go past its start.
untrimmed :: Monad m => (Number -> m Number) -> Path -> m (Path, Maybe (Number, Number))
untrimmed hold path = case path of
  Line {} -> pure (path, Nothing)
  Bezier {} -> pure (path, Nothing)
  Round {} -> pure (path, Nothing)
  Trim s e inner -> untrimmed hold inner >>= \(whole, before) -> case (whole, before) of
    (Round {}, Nothing) -> do
      middle <- hold ((s + e) / 2)
      half <- hold (smaller 0.5 (abs (e - s) / 2))
      pure (whole, Just (middle - half, middle + half))
    (Round {}, Just (u, v)) -> do
      (low, high) <- ordered
      left <- (,) <$> hold (u + low * (v - u)) <*> hold (u + high * (v - u))
      pure (whole, Just left)
    (Line a b, _) -> do
      (low, high) <- ordered
      shorter <- Line <$> held (between a b low) <*> held (between a b high)
      pure (shorter, Just (still before low high))
    (Bezier a b c, _) -> do
      (low, high) <- ordered
      (u, v) <- timesAt hold (a, b, c) (low, high)
      let bent = between (between a b u) (between b c u) v
      shorter <- Bezier <$> held (bezier a b c u) <*> held bent <*> held (bezier a b c v)
      pure (shorter, Just (still before low high))
    (Trim {}, _) -> error "untrimmed takes trims away"
    where
      ordered = (,) <$> hold (clamp 0 1 (smaller s e)) <*> hold (clamp 0 1 (larger s e))
      held p = Point <$> hold p.x <*> hold p.y
      -- A trim of nothing is still nothing.
      still before low high = maybe (low, high) (\(u, v) -> (0, (high - low) * (v - u))) before

-- | How far through a bezier's sums you are, for two places along its length. It measures the curve as 8 lines.
timesAt :: Monad m => (Number -> m Number) -> (Point, Point, Point) -> (Number, Number) -> m (Number, Number)
timesAt hold (a, b, c) (s, e) = do
  lengths <- mapM hold [ away (bezier a b c (Const (i / 8 + 1 / 8)) `minus` bezier a b c (Const (i / 8))) | i <- [0 .. 7] ]
  starts <- sequence (scanl (\before long -> before >>= \x -> hold (x + long)) (pure 0) lengths)
  let at k = hold (foldr1 (+) [ clamp 0 1 ((k * last starts - before) / long) | (before, long) <- zip starts lengths ] / 8)
  (,) <$> at s <*> at e

bezier :: Point -> Point -> Point -> Number -> Point
bezier a b c t = Point (on a.x b.x c.x) (on a.y b.y c.y)
  where on f g h = f + t * (2 * (g - f) + t * (f - 2 * g + h))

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
