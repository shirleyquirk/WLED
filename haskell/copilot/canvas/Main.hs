-- Trails, blur and fire in Copilot: step() is one cell, taken in reading order. A stream that
-- repeats after exactly one canvas is the last tick, so older entries are the neighbours.
module Main where
import Prelude hiding ((++), (<), (>), drop, replicate)
import Copilot.Language
import qualified Prelude as P
import Copilot.Compile.C99 (compile)
import Copilot.Language.Reify (reify)

n :: Int
n = 24

main :: IO ()
main = reify spec P.>>= compile "canvas"
  where
    spec = trigger "cell" true [arg heat]
    heat = P.replicate (n * n + n) 0 ++ now
    -- Entry 0 of heat is n cells before this cell's place in the last tick: the row before.
    now = local (0.2325 * (at 0 + at (n - 1) + at (n + 1) + at (2 * n))) (\old -> mux (old > sparks) old sparks)
    at k = drop k heat
    sparks = extern "sparks" Nothing :: Stream Float
