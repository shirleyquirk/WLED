-- | A map from whole numbers (0 and up), small enough to need no package.
module Table (Table, empty, find, require, put, fromPairs) where

import qualified Data.List as List
import Data.Maybe (fromMaybe)

-- | The key's binary digits, lowest first, choose the way down.
data Table a = Empty | Fork (Maybe a) (Table a) (Table a)

empty :: Table a
empty = Empty

find :: Int -> Table a -> Maybe a
find _ Empty = Nothing
find 0 (Fork here _ _) = here
find key (Fork _ evens odds) = find (key `div` 2) (if even key then evens else odds)

-- | For a key that was certainly put there. If it's missing, that's a bug in this program and not in
-- anyone's effect. It is the only place that may call 'error' (.hlint.yaml checks).
require :: Int -> Table a -> a
require key = fromMaybe (error ("bug: nothing stored for signal " ++ show key)) . find key

put :: Int -> a -> Table a -> Table a
put key new Empty = put key new (Fork Nothing Empty Empty)
put 0 new (Fork _ evens odds) = Fork (Just new) evens odds
put key new (Fork here evens odds)
  | even key = Fork here (put (key `div` 2) new evens) odds
  | otherwise = Fork here evens (put (key `div` 2) new odds)

-- | If a key comes twice, the later one stays.
fromPairs :: [(Int, a)] -> Table a
fromPairs = List.foldl' (\table (key, new) -> put key new table) empty
