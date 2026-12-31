-- | As "Data.Map.Lazy", but what goes in is worked out first.
module Data.Map.Strict
  ( Map, empty, null, size, member, lookup, (!), insert, fromList, toList, toAscList, keys, map
  ) where

import Prelude hiding (lookup, map, null)

import Data.Map.Lazy hiding (insert)
import qualified Data.Map.Lazy as Lazy

insert :: Ord k => k -> a -> Map k a -> Map k a
insert k a t = a `seq` Lazy.insert k a t
