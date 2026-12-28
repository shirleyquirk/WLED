-- A map from whole numbers, small enough to need no package.
module Table (Table, empty, find, put) where

data Table a = Empty | Fork (Maybe a) (Table a) (Table a)

empty :: Table a
empty = Empty

find :: Int -> Table a -> Maybe a
find _ Empty = Nothing
find 0 (Fork here _ _) = here
find k (Fork _ evens odds) = find (k `div` 2) (if even k then evens else odds)

put :: Int -> a -> Table a -> Table a
put k x Empty = put k x (Fork Nothing Empty Empty)
put 0 x (Fork _ evens odds) = Fork (Just x) evens odds
put k x (Fork here evens odds)
  | even k    = Fork here (put (k `div` 2) x evens) odds
  | otherwise = Fork here evens (put (k `div` 2) x odds)
