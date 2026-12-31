-- | The part of `containers` that patches use, for MicroHs, which doesn't come with it. A size-balanced tree.
module Data.Map.Lazy
  ( Map, empty, null, size, member, lookup, (!), insert, fromList, toList, toAscList, keys, map
  ) where

import Prelude hiding (lookup, map, null)

infixl 9 !

data Map k a = Tip | Bin !Int k a (Map k a) (Map k a)

instance Functor (Map k) where fmap = map

empty :: Map k a
empty = Tip

size :: Map k a -> Int
size t = case t of { Tip -> 0; Bin n _ _ _ _ -> n }

null :: Map k a -> Bool
null t = size t == 0

lookup :: Ord k => k -> Map k a -> Maybe a
lookup k t = case t of
  Tip -> Nothing
  Bin _ j a l r -> case compare k j of { LT -> lookup k l; GT -> lookup k r; EQ -> Just a }

member :: Ord k => k -> Map k a -> Bool
member k = maybe False (const True) . lookup k

(!) :: Ord k => Map k a -> k -> a
t ! k = maybe (error "Map.!: no such key") id (lookup k t)

insert :: Ord k => k -> a -> Map k a -> Map k a
insert k a t = case t of
  Tip -> Bin 1 k a Tip Tip
  Bin n j b l r -> case compare k j of
    LT -> balance j b (insert k a l) r
    GT -> balance j b l (insert k a r)
    EQ -> Bin n k a l r

bin :: k -> a -> Map k a -> Map k a -> Map k a
bin k a l r = Bin (size l + size r + 1) k a l r

-- | After one side grew by one.
balance :: k -> a -> Map k a -> Map k a -> Map k a
balance k a l r
  | size l + size r < 2 = bin k a l r
  | size r > 3 * size l, Bin _ rk ra rl rr <- r =
      case rl of
        Bin _ j b x y | size rl >= 2 * size rr -> bin j b (bin k a l x) (bin rk ra y rr)
        _ -> bin rk ra (bin k a l rl) rr
  | size l > 3 * size r, Bin _ lk la ll lr <- l =
      case lr of
        Bin _ j b x y | size lr >= 2 * size ll -> bin j b (bin lk la ll x) (bin k a y r)
        _ -> bin lk la ll (bin k a lr r)
  | otherwise = bin k a l r

map :: (a -> b) -> Map k a -> Map k b
map f t = case t of { Tip -> Tip; Bin n k a l r -> Bin n k (f a) (map f l) (map f r) }

toAscList, toList :: Map k a -> [(k, a)]
toAscList t = go t []
  where go s rest = case s of { Tip -> rest; Bin _ k a l r -> go l ((k, a) : go r rest) }
toList = toAscList

keys :: Map k a -> [k]
keys = fmap fst . toAscList

fromList :: Ord k => [(k, a)] -> Map k a
fromList = go Tip
  where go t kas = case kas of { [] -> t; (k, a) : rest -> let t' = insert k a t in t' `seq` go t' rest }
