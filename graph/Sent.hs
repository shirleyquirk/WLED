{-# LANGUAGE OverloadedRecordDot #-}
-- | Checks the format on every patch in Guide.hs: it looks the same after going through bytes, and damaged bytes are
-- refused or still make a graph that runs. With a name, lists that patch as a board would get it. With `files`, writes what
-- `playertest.nim` and `playerbench.nim` need: the patches, their colours, and the damaged bytes.
module Main (main) where

import Control.Exception (SomeException, evaluate, try)
import Control.Monad (unless)
import qualified Data.ByteString as Bytes
import qualified Data.ByteString.Builder as B
import qualified Data.Map.Strict as Map
import GHC.Float (double2Float)
import System.Environment (getArgs)
import System.Exit (exitFailure)
import System.IO (IOMode (WriteMode), withBinaryFile)

import Format
import Graph (Nodes, Wire)
import Guide (guide)
import Meaning
import Patch (Lights, Patch, build)

main :: IO ()
main = getArgs >>= \names -> case names of
  ["files"] -> do
    places <- readPlaces
    mapM_ (writePatch places) guide
    write "build/damaged" (foldMap verdict (cut ++ changed))
  [name] | Just patch <- lookup name guide -> do
    let bytes = orStop (save 25 (build patch))
    putStr (list (fst (orStop (load bytes))) ++ show (Bytes.length bytes) ++ " bytes\n")
  [] -> do
    places <- readPlaces
    putStrLn "patch     bytes  steps  furthest off, of 255"
    oks <- mapM (whole places) guide
    unless (and oks) (putStrLn "NOT THE SAME" >> exitFailure)
    unless (all (either (const True) (const False) . load) cut) (putStrLn "a cut-off file was accepted" >> exitFailure)
    results <- mapM (survives (take 3 places)) changed
    putStrLn (show (length cut) ++ " files cut short, all refused")
    putStrLn (show (length changed) ++ " files with one byte changed: " ++ show (length (filter (== Just False) results)) ++ " refused, "
              ++ show (length (filter (== Just True) results)) ++ " ran, " ++ show (length (filter (== Nothing) results)) ++ " crashed")
    unless (all (/= Nothing) results) exitFailure
  _ -> putStrLn "no patch of that name in Guide.hs"
  where
    readPlaces = map (pair . map read . words) . lines <$> readFile "build/lights.txt"
    pair xs = case xs of { [x, y] -> (x, y); _ -> error "two numbers a light" }
    files = [ orStop (save 25 (build p)) | (_, p) <- guide ]
    cut = [ Bytes.take n f | f <- files, n <- [0 .. Bytes.length f - 1] ]
    changed = [ Bytes.concat [Bytes.take n f, Bytes.singleton b, Bytes.drop (n + 1) f]
              | f <- files, n <- [0, 1 + Bytes.length f `div` 300 .. Bytes.length f - 1], b <- [0, 1, 2, 5, 33, 127, 128, 255, Bytes.index f n + 1, Bytes.index f n - 1], b /= Bytes.index f n ]
    -- Whether it should be accepted, how long it is, and the bytes.
    verdict f = B.word8 (either (const 0) (const 1) (load f)) <> B.word16LE (fromIntegral (Bytes.length f)) <> B.byteString f

write :: FilePath -> B.Builder -> IO ()
write path what = withBinaryFile path WriteMode (`B.hPutBuilder` what)

-- | A patch's bytes, and its colours for some ticks from three seconds in: four 32-bit fractions for each light.
writePatch :: [(Double, Double)] -> (String, Patch Lights) -> IO ()
writePatch places (name, patch) = do
  Bytes.writeFile ("build/" ++ name ++ ".patch") (orStop (save 25 graph))
  write ("build/" ++ name ++ ".colours") (foldMap (B.floatLE . double2Float) (coloursAt [3 + k / 25 | k <- [0 .. 9]] places graph))
  where graph = build patch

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
colours = coloursAt [3, 3.04, 3.08]

coloursAt :: [Double] -> [(Double, Double)] -> (Wire, Nodes) -> [Double]
coloursAt times places (out, nodes) = [ c | tick <- run OnlyNear Map.empty nodes places times, Lit lights <- [tick Map.! out], light <- lights, c <- light ]

-- | Whether some bytes are accepted. Nothing if they're accepted and then can't be run.
survives :: [(Double, Double)] -> Bytes.ByteString -> IO (Maybe Bool)
survives places bytes = case load bytes of
  Left _ -> pure (Just False)
  Right (_, graph) -> either (\e -> Nothing <$ print (e :: SomeException)) (const (pure (Just True))) =<< try (evaluate (sum (colours places graph)))
