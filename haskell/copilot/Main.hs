-- | The same effects through NASA's Copilot, to see the C99 it writes.
-- Time, place and the phase come from outside.
module Main (main) where

import qualified Copilot.Compile.C99 as C99
import Copilot.Language (Stream, arg, constF, extern, local, mux, trigger)
import qualified Copilot.Language as Cop
import Copilot.Language.Reify (reify)
import qualified Data.List as List
import Effects (ripples)
import Light (Light (..))
import Signal (Axis (..), BinaryOp (..), Knob (..), Node (..), Signal, UnaryOp (..))
import qualified Signal as S
import System.Environment (getArgs)
import System.Exit (exitFailure)
import qualified Table
import Text.Read (readMaybe)

now, lightX, lightY, lightHeight :: Stream Float
now = extern "now" Nothing
lightX = extern "px" Nothing
lightY = extern "py" Nothing
lightHeight = extern "ph" Nothing

-- | Whether to name operations that are used twice with Copilot's 'local', or write them out again.
data Sharing = Local | Plain

-- | Nothing if a signal needs something this experiment doesn't cover.
toStreams :: Sharing -> [Signal] -> Maybe [Stream Float]
toStreams sharing outputs = do
  streams <- List.foldl' addStream (Just Table.empty) (S.reach outputs)
  Just [Table.require (S.ident output) streams | output <- outputs]
  where
    addStream soFar signal = do
      streams <- soFar
      stream <- toStream sharing (fmap (\input -> Table.require (S.ident input) streams) (S.node signal))
      Just (Table.put (S.ident signal) stream streams)

toStream :: Sharing -> Node (Stream Float) -> Maybe (Stream Float)
toStream sharing operation = case operation of
  Const number -> Just (constant number)
  Now -> Just now
  Place AxisX -> Just lightX
  Place AxisY -> Just lightY
  Place AxisHeight -> Just lightHeight
  KnobNode knob -> Just (extern (knobName knob) Nothing)
  Phase _ -> Just (extern "phase" Nothing)
  Named _ inner -> Just inner
  Unary op a -> unary op a
  Binary op a b -> Just (binary op a b)
  Play {} -> Nothing
  where
    unary op a = case op of
      Sine -> Just (sin (a * constant (2 * pi)))
      Root -> Just (sqrt a)
      Abs -> Just (abs a)
      Floor -> Nothing
    binary op a b = case op of
      Add -> a + b
      Sub -> a - b
      Mul -> a * b
      Div -> a / b
      Min -> usedTwice a b (\a' b' -> mux (a' Cop.< b') a' b')
      Max -> usedTwice a b (\a' b' -> mux (a' Cop.> b') a' b')
      Above -> mux (a Cop.> b) (constant 1) (constant 0)
    usedTwice a b use = case sharing of
      Local -> local a (local b . use)
      Plain -> use a b

constant :: Double -> Stream Float
constant = constF . realToFrac

-- | The fractal from Effects.hs, with a choice of depth.
fractal :: Int -> Signal
fractal depth = fold depth S.x S.y
  where
    fold :: Int -> Signal -> Signal -> Signal
    fold 0 u v = S.clamp 0 1 (1 - S.root (u * u + v * v))
    fold n u v = fold (n - 1) (abs u * 1.5 - 0.5 - v * turn) (abs v * 1.5 - 0.4 + u * turn)
    turn = 0.3 * S.wave (S.time / 16)

main :: IO ()
main = do
  arguments <- getArgs
  case arguments of
    [sharing, effect]
      | Just outputs <- chosen effect,
        Just streams <- toStreams (if sharing == "local" then Local else Plain) outputs -> do
          spec <- reify (trigger "light" Cop.true (map arg streams))
          C99.compile (sharing ++ effect) spec
    _ -> putStrLn "Usage: local|plain, then ripples or the fractal's depth" >> exitFailure

chosen :: String -> Maybe [Signal]
chosen "ripples" = Just [red ripples, green ripples, blue ripples]
chosen depth = fmap (\levels -> [fractal levels]) (readMaybe depth)
