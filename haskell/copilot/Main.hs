-- The same effects through NASA's Copilot, to see the C99 it writes.
-- Time, place and the phase come from outside.
module Main where

import System.Environment (getArgs)
import Copilot.Language (Stream, arg, constF, extern, local, mux, trigger)
import qualified Copilot.Language as Cop
import Copilot.Language.Reify (reify)
import qualified Copilot.Compile.C99 as C99
import qualified Signal as S
import qualified Light as L
import qualified Effects as E
import qualified Table as T

now, px, py, ph :: Stream Float
now = extern "now" Nothing
px = extern "px" Nothing
py = extern "py" Nothing
ph = extern "ph" Nothing

toStream :: Bool -> [S.Signal] -> [Stream Float]
toStream shared outs = go T.empty (S.reach outs)
  where
    go t [] = map (get t) outs
    go t (s : ss) = go (T.put (S.ident s) (one t s) t) ss
    get t s = maybe (error "lost") id (T.find (S.ident s) t)
    k v = constF (realToFrac (v :: Double))
    one t s = let as = map (get t) (S.args s) in case (S.op s, as) of
      (S.Const v, _) -> k v
      (S.Now, _) -> now
      (S.Place i, _) -> [px, py, ph] !! i
      (S.Knob n _ _ _, _) -> extern n Nothing
      (S.Phase, _) -> extern "phase" Nothing
      (S.Named _, [a]) -> a
      (S.Add, [a, b]) -> a + b
      (S.Sub, [a, b]) -> a - b
      (S.Mul, [a, b]) -> a * b
      (S.Div, [a, b]) -> a / b
      (S.Min, [a, b]) -> two a b (\a' b' -> mux (a' Cop.< b') a' b')
      (S.Max, [a, b]) -> two a b (\a' b' -> mux (a' Cop.> b') a' b')
      (S.Above, [a, b]) -> mux (a Cop.> b) (k 1) (k 0)
      (S.Sine, [a]) -> sin (a * k (2 * pi))
      (S.Root, [a]) -> sqrt a
      (S.Abs, [a]) -> abs a
      _ -> error "not in this test"
    two a b f = if shared then local a (\a' -> local b (\b' -> f a' b')) else f a b

main :: IO ()
main = do
  [how, n] <- getArgs
  let depth = read n :: Int
      go :: Int -> S.Signal -> S.Signal -> S.Signal
      go 0 u v = S.clamp 0 1 (1 - S.root (u * u + v * v))
      go i u v = go (i - 1) (abs u * 1.5 - 0.5 - v * turn) (abs v * 1.5 - 0.4 + u * turn)
      turn = 0.3 * S.wave (S.time / 16)
      outs | depth == 99 = let L.Light r g b _ = E.ripples in [r, g, b]
           | otherwise = [go depth S.x S.y]
  spec <- reify (trigger "light" Cop.true (map arg (toStream (how == "local") outs)))
  C99.compile (how ++ n) spec
