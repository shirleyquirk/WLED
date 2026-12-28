module Main where

import Effects
import Program
import Reference

-- programs.h for the board; expected.txt for the check.
main :: IO ()
main = do
  writeFile "programs.h" (concat
    [ cSource n p ++ "static const uint8_t " ++ n ++ "_b[] __attribute__((aligned(4))) = {" ++ concatMap ((++ ",") . show) (bytes p) ++ "};\n"
    | (n, l) <- effects, let p = program l ]
    ++ "#define EVERY(X) " ++ concat [ "X(" ++ n ++ ") " | (n, _) <- effects ] ++ "\n")
  writeFile "expected.txt" (unlines [ unwords (map show row) | (_, l) <- effects, row <- frames l 0.04 times places ])
  mapM_ putStrLn [ n ++ ": " ++ show (length (bytes p)) ++ " bytes, " ++ show (length (perFrame p)) ++ " sums a frame, "
                   ++ show (length (perLight p)) ++ " a light, " ++ show (vectors p - 3) ++ " slots"
                 | (n, l) <- effects, let p = program l ]
  where
    times = [ 7.5 + 0.04 * fromIntegral i | i <- [0 .. 24 :: Int] ]
    places = [ (cos a * r, sin a * r, h) | i <- [0 .. 19 :: Int], let { h = fromIntegral i / 19; a = 2.4 * fromIntegral i; r = 0.9 - 0.7 * h } ]
