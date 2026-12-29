module Main where

import Effects
import Program
import Reference
import Signal (Grid(..))

-- shows.h for the board; expected.txt for the check.
main :: IO ()
main = do
  writeFile "shows.h" (concat [ "static const uint8_t " ++ n ++ "_b[] __attribute__((aligned(4))) = {" ++ concatMap ((++ ",") . show) (showBytes (compile l)) ++ "};\n" | (n, l) <- effects ]
    ++ "#define EVERY(X) " ++ concat [ "X(" ++ n ++ ") " | (n, _) <- effects ] ++ "\n")
  mapM_ putStrLn [ n ++ ": " ++ show (length (showBytes s)) ++ " bytes; " ++ unwords [ kind k ++ ":" ++ show (length (perLight p)) | (k, p) <- ps ]
                 | (n, l) <- effects, let s@(Show' ps) = compile l ]
  writeFile "expected.txt" (unlines [ unwords (map show row) | (_, l) <- effects, row <- frames l 0.04 times places ])
  where
    kind g = case g of { Nothing -> "lights"; Just (Cells 1) -> "single"; Just (Cells k) -> show k ++ "x" ++ show k; Just (Diffused k) -> show k ++ "x" ++ show k ++ " diffused"; Just Lights -> "every light" }
    times = [ 7.52 + 0.04 * fromIntegral i | i <- [0 .. 11 :: Int] ]
    places = [ (cos a * r, sin a * r, h) | i <- [0 .. 39 :: Int], let { h = fromIntegral i / 39; a = 2.4 * fromIntegral i; r = 0.9 - 0.7 * h } ]
