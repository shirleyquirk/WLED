{-# LANGUAGE OverloadedRecordDot #-}
-- | Checks the format on every patch in Guide.hs: it looks the same after going through bytes, and damaged bytes are
-- refused or still make a graph that runs. With a name, lists that patch as a board would get it.
module Main (main) where

import Control.Exception (SomeException, evaluate, try)
import Control.Monad (unless)
import qualified Data.ByteString as Bytes
import qualified Data.Map.Strict as Map
import System.Environment (getArgs)
import System.Exit (exitFailure)

import Format
import Graph (Nodes, Wire)
import Guide (guide)
import Meaning
import Patch (Lights, Patch, build)

main :: IO ()
main = getArgs >>= \names -> case names of
  [name] | Just patch <- lookup name guide -> do
    let bytes = orStop (save 25 (build patch))
    putStr (list (fst (orStop (load bytes))) ++ show (Bytes.length bytes) ++ " bytes\n")
  [] -> do
    places <- map (pair . map read . words) . lines <$> readFile "build/lights.txt"
    putStrLn "patch     bytes  steps  furthest off, of 255"
    oks <- mapM (whole places) guide
    unless (and oks) (putStrLn "NOT THE SAME" >> exitFailure)
    let files = [ orStop (save 25 (build p)) | (_, p) <- guide ]
        cut = [ Bytes.take n f | f <- files, n <- [0 .. Bytes.length f - 1] ]
        changed = [ Bytes.concat [Bytes.take n f, Bytes.singleton b, Bytes.drop (n + 1) f]
                  | f <- files, n <- [0 .. Bytes.length f - 1], b <- [0, 1, 2, 5, 33, 127, 128, 255, Bytes.index f n + 1, Bytes.index f n - 1], b /= Bytes.index f n ]
    unless (all (either (const True) (const False) . load) cut) (putStrLn "a cut-off file was accepted" >> exitFailure)
    results <- mapM (survives (take 3 places)) changed
    putStrLn (show (length cut) ++ " files cut short, all refused")
    putStrLn (show (length changed) ++ " files with one byte changed: " ++ show (length (filter (== Just False) results)) ++ " refused, "
              ++ show (length (filter (== Just True) results)) ++ " ran, " ++ show (length (filter (== Nothing) results)) ++ " crashed")
    unless (all (/= Nothing) results) exitFailure
  _ -> putStrLn "no patch of that name in Guide.hs"
  where pair xs = case xs of { [x, y] -> (x, y); _ -> error "two numbers a light" }

orStop :: Either String a -> a
orStop = either errorWithoutStackTrace id

-- | Colours after the bytes are read back, against the graph they came from. The bytes hold smaller fractions, so they can
-- differ a little. Writing what was read must give the same bytes.
whole :: [(Double, Double)] -> (String, Patch Lights) -> IO Bool
whole places (name, patch) = do
  let graph = build patch
      bytes = orStop (save 25 graph)
      (sent, back) = orStop (load bytes)
      off = maximum (zipWith (\a b -> abs (a - b)) (colours places graph) (colours places back))
  putStrLn (concat (zipWith pad [10, 7, 7, 0] [name, show (Bytes.length bytes), show (length sent.steps), show (255 * off)]))
  pure (255 * off < 0.5 && save 25 back == Right bytes)
  where pad k s = s ++ replicate (k - length s) ' '

colours :: [(Double, Double)] -> (Wire, Nodes) -> [Double]
colours places (out, nodes) = [ c | tick <- run OnlyNear Map.empty nodes places [3, 3.04, 3.08], Lit lights <- [tick Map.! out], light <- lights, c <- light ]

-- | Whether some bytes are accepted. Nothing if they're accepted and then can't be run.
survives :: [(Double, Double)] -> Bytes.ByteString -> IO (Maybe Bool)
survives places bytes = case load bytes of
  Left _ -> pure (Just False)
  Right (_, graph) -> either (\e -> Nothing <$ print (e :: SomeException)) (const (pure (Just True))) =<< try (evaluate (sum (colours places graph)))
