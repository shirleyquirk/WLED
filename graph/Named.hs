{-# LANGUAGE GADTs, FlexibleInstances #-}
-- | Inputs given by name or by position, whichever reads better: `stamp { size = 2 }` or `stamp place 2 paint`.
-- By name, a node is a record of defaults and the brackets change some of them.
-- Try it with `runghc Named.hs`.
module Main where

type Number = Double
data Overlap = OnTop | Brightest deriving Show
data Shape = Shape
data Grid = Grid

-- Nodes share a field where they share an input's name. Naming only inputs that belong to another
-- node, as in `fill { size = 6 }`, compiles and fails when the patch is run.
data Patch a
  = Done a
  | forall b. Then (Patch b) (b -> Patch a)
  | a ~ Shape => Stamp { overlap :: Overlap, at :: (Number, Number), size :: Number
                       , paint :: (Number, Number) -> Number }
  | a ~ Grid => Fill { cells :: Int, at :: (Number, Number), value :: Number }

instance Functor Patch where fmap f p = p >>= Done . f
instance Applicative Patch where { pure = Done; f <*> p = f >>= \g -> fmap g p }
instance Monad Patch where (>>=) = Then

-- | `stamp` is a node when brackets or nothing follow it, and a function when inputs do.
class Stamped r where stamp :: r
instance a ~ Shape => Stamped (Patch a) where
  stamp = Stamp { overlap = OnTop, at = (0, 0), size = 1, paint = const 1 }
instance (p ~ (Number, Number), n ~ Number, f ~ ((Number, Number) -> Number), r ~ Patch Shape)
    => Stamped (p -> n -> f -> r) where
  stamp p n f = Stamp { overlap = OnTop, at = p, size = n, paint = f }

fill :: Patch Grid
fill = Fill { cells = 12, at = (0, 0), value = 0 }

run :: Patch a -> IO a
run (Done a) = pure a
run (Then p f) = run p >>= run . f
run (Stamp o a s f) = Shape <$ print (o, a, s, f (0.5, 0))
run (Fill c a v) = Grid <$ print (c, a, v)

main :: IO ()
main = run $ do
  _ <- fill { cells = 6, value = 2 * 0.25 }
  _ <- stamp { size = 0.8 * (0.3 + 0.5), at = (1, 2)
             , paint = \(u, v) -> 1 - sqrt (u * u + v * v) }
  _ <- stamp (1, 2) (0.8 * (0.3 + 0.5)) $ \(u, v) -> 1 - sqrt (u * u + v * v)
  _ <- stamp { overlap = Brightest }
  pure ()
