-- Things that happen. Tidal's idea, written from scratch: a pattern answers
-- "which events touch this span?". Each one also knows how many cycles it takes
-- to come round again, which is what lets the board hold it as a short list.
module Pattern where

type Time    = Rational                       -- 1 = one cycle
data Span    = Span Time Time
data Event a = Event { start, stop :: Time, value :: a }

data Pattern a = Pattern { cycles :: Integer, query :: Span -> [Event a] }

instance Functor Pattern where
  fmap f (Pattern n q) = Pattern n (\s -> [ Event a b (f v) | Event a b v <- q s ])

-- Things that can be moved about in time: patterns, signals and lights.
class InTime a where
  late :: Time -> a -> a
  slow :: Time -> a -> a

fast :: InTime a => Time -> a -> a
fast n = slow (1 / n)

instance InTime (Pattern a) where
  late d (Pattern n q) = Pattern n (\(Span a b) ->
    [ Event (s + d) (e + d) v | Event s e v <- q (Span (a - d) (b - d)) ])
  slow k (Pattern n q) = Pattern (ceilingTo (fromInteger n * k)) (\(Span a b) ->
    [ Event (s * k) (e * k) v | Event s e v <- q (Span (a / k) (b / k)) ])
    where ceilingTo r = head [ m | i <- [1 ..], let x = r * fromInteger i
                                 , let m = round x, fromInteger m == x ]

steps :: [Maybe a] -> Pattern a               -- one cycle, repeated forever
steps xs = Pattern 1 (\(Span a b) ->
  [ Event s e v
  | c <- [floor a .. floor b :: Integer]
  , (i, Just v) <- zip [0 ..] xs
  , let s = fromInteger c + fromInteger i / n
        e = s + 1 / n
  , s <= b, e > a ])
  where n = fromIntegral (length xs)

euclid :: Int -> Int -> Pattern Double        -- k hits spread over n steps
euclid k n = steps [ if i * k `mod` n < k then Just 1 else Nothing | i <- [0 .. n - 1] ]

stack :: [Pattern a] -> Pattern a             -- all at once
stack ps = Pattern (foldr (lcm . cycles) 1 ps) (\s -> concatMap (`query` s) ps)

rev :: Pattern a -> Pattern a                 -- each cycle backwards
rev (Pattern n q) = Pattern n (\(Span a b) ->
  [ Event s e v | c <- [floor a .. floor b :: Integer]
  , let flipped t = 2 * fromInteger c + 1 - t
  , Event s' e' v <- q (Span (fromInteger c) (fromInteger c + 1))
  , s' >= fromInteger c, s' < fromInteger c + 1
  , let { s = flipped e'; e = flipped s' }, s <= b, e > a ])

every :: Integer -> (Pattern a -> Pattern a) -> Pattern a -> Pattern a
every k f p = Pattern (k * lcm (cycles p) (cycles (f p))) (\(Span a b) ->
  [ ev | c <- [floor a .. floor b :: Integer]
  , ev <- query (if c `mod` k == k - 1 then f p else p) (Span (fromInteger c) (fromInteger c + 1))
  , floor (start ev) == c, start ev <= b, stop ev > a ])
