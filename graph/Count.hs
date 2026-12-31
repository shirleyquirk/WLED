{-# LANGUAGE OverloadedRecordDot #-}
-- | Checks that looking only at nearby circles changes nothing, and counts the work. Fails if a light differs.
module Main (main) where

import Control.Monad (unless)
import qualified Data.Map.Strict as Map
import System.Exit (exitFailure)
import Graph (Wire)
import Meaning
import Patch
import Patches

main :: IO ()
main = do
  places <- map (pair . map read . words) . lines <$> readFile "build/lights.txt"
  putStrLn "cells     spread  tried by all  only near  a light  cells asked for"
  same <- mapM (row places) [ (n, spread) | n <- [12, 48], spread <- [1, 2, 3, 5] ]
  let others = [ lit TryAll places p Map.empty == lit OnlyNear places p Map.empty | p <- [spots, flowers] ]
  putStrLn ("widest a circle can get in spots: " ++ show (map snd (worst (snd (build spots)))))
  unless (and same && and others) (putStrLn "NOT THE SAME" >> exitFailure)
  putStrLn "every light the same, both ways"
  where pair xs = case xs of { [x, y] -> (x, y); _ -> error "two numbers a light" }

row :: [(Double, Double)] -> (Int, Double) -> IO Bool
row places (n, spread) = do
  let knobs = Map.singleton "spread" spread
      tally how = head [ work places v | v@Stamps {} <- Map.elems (last (ticks how places (dots n) knobs)) ]
      near = tally OnlyNear
  putStrLn (concat (zipWith pad [10, 8, 14, 11, 9, 0]
    [ show n ++ " x " ++ show n, show spread, show ((tally TryAll).circlesTried), show (near.circlesTried)
    , show (fromIntegral (round (10 * fromIntegral (near.circlesTried) / fromIntegral (length places) :: Double) :: Int) / 10 :: Double)
    , show (near.cellsAsked) ++ " of " ++ show (near.cellsThere) ]))
  pure (lit TryAll places (dots n) knobs == lit OnlyNear places (dots n) knobs)
  where pad k s = s ++ replicate (k - length s) ' '

ticks :: How -> [(Double, Double)] -> Patch Lights -> Knobs -> [Map.Map Wire Value]
ticks how places patch knobs = run how knobs (snd (build patch)) places [3, 3.04]

lit :: How -> [(Double, Double)] -> Patch Lights -> Knobs -> [[[Double]]]
lit how places patch knobs = [ colours | tick <- ticks how places patch knobs, Lit colours <- [tick Map.! fst (build patch)] ]
