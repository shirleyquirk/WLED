-- | Works out both patches, for draw.py to turn into pictures.
module Main (main) where

import qualified Data.Map.Strict as Map
import Graph
import Patches

main :: IO ()
main = do
  places <- map readPlace . lines <$> readFile "build/lights.txt"
  mapM_ (save places) [("spots", spots), ("ball", ball)]

readPlace :: String -> (Double, Double)
readPlace line = case map read (words line) of
  [x, y] -> (x, y)
  _ -> error "two numbers a light"

save :: [(Double, Double)] -> (String, Patch Lights) -> IO ()
save places (name, patch) = do
  let (_, nodes) = build patch
      ticks = run OnlyNear Map.empty nodes places [ fromIntegral i / 25 | i <- [0 .. 124 :: Int] ]
  writeFile ("build/" ++ name ++ ".nodes") (unlines [ show w ++ " " ++ title n | (w, n) <- Map.toList nodes ])
  writeFile ("build/" ++ name ++ ".frames") (unlines [ line | (tick, True) <- zip ticks (cycle [True, False]), line <- concatMap values (Map.toList tick) ++ ["end"] ])

values :: (Wire, Value) -> [String]
values (w, v) = case v of
  Pixels wide high px -> [unwords (show w : show wide : show high : colours (Map.elems px))]
  Lit ls -> [unwords (show w : "0" : "0" : colours ls)]
  _ -> []
  where colours cs = [ show (round (255 * sqrt (max 0 (min 1 c))) :: Int) | rgba <- cs, c <- take 3 rgba ]
