-- Draws one frame of the halftone the slow way, as a picture any viewer opens: make halftone
module Main where

import Halftone
import Reference

main :: IO ()
main = writeFile "build/halftone.ppm" (unlines (["P3", unwords [show across, show across], "255"] ++ map (show . shade) (concat (frames halftone 0.04 [3] spots'))))
  where
    across = 81 :: Int
    spots' = [ (x, negate y, 0) | y <- line, x <- line ]
    line = [ 2 * fromIntegral i / fromIntegral (across - 1) - 1 | i <- [0 .. across - 1] ]
    shade v = round (255 * sqrt (max 0 (min 1 v))) :: Int
