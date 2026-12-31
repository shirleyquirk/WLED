-- | The part of `containers` that patches use, for MicroHs.
module Data.Set (Set, empty, member, insert) where

import qualified Data.Map.Lazy as Map

newtype Set a = Set (Map.Map a ())

empty :: Set a
empty = Set Map.empty

member :: Ord a => a -> Set a -> Bool
member a (Set m) = Map.member a m

insert :: Ord a => a -> Set a -> Set a
insert a (Set m) = Set (Map.insert a () m)
