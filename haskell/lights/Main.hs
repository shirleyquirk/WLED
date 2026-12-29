-- | Writes programs.h for the board, and expected.txt for board/check.c to compare with.
module Main (main) where

import CSource (cSource)
import Effects (effects)
import Encode (bytes)
import Light (Light, rgb)
import Program (Program (..), explain, firstFreeSlot, program)
import Reference (Position (..), frames)
import Signal (clamp, x, y)
import System.Exit (exitFailure)

main :: IO ()
main = case traverse build tried of
  Left problem -> putStrLn problem >> exitFailure
  Right built -> do
    writeFile "programs.h" (concatMap (uncurry headerEntry) built ++ everyMacro (map fst built))
    writeFile "expected.txt" (unlines (concatMap (expectedRows . snd) tried))
    mapM_ (putStrLn . uncurry summary) built

-- | The effects, and one that isn't pretty but needs its colours kept while others are worked out.
tried :: [(String, Light)]
tried = effects ++ [("keeps", rgb slope (held * y) (held * x * y + 0.2))]
  where
    slope = 0.5 + x
    held = clamp 0 1 slope

build :: (String, Light) -> Either String (String, Program)
build (name, light) = case program light of
  Left problem -> Left (name ++ ": " ++ explain problem)
  Right compiled -> Right (name, compiled)

headerEntry :: String -> Program -> String
headerEntry name compiled =
  cSource name compiled
    ++ ("static const uint8_t " ++ name ++ "_b[] __attribute__((aligned(4))) = {")
    ++ concatMap ((++ ",") . show) (bytes compiled)
    ++ "};\n"

everyMacro :: [String] -> String
everyMacro names = "#define EVERY(X) " ++ concat ["X(" ++ name ++ ") " | name <- names] ++ "\n"

summary :: String -> Program -> String
summary name compiled =
  concat
    [ name ++ ": ",
      show (length (bytes compiled)) ++ " bytes, ",
      show (length (perFrame compiled)) ++ " steps a frame, ",
      show (length (perLight compiled)) ++ " a light, ",
      show (perLightCount compiled - firstFreeSlot) ++ " slots"
    ]

-- | One row for each frame. The times and places are the same as in board/check.c.
expectedRows :: Light -> [String]
expectedRows light = map (unwords . map show) (frames light frameTime times positions)
  where
    frameTime = 0.04
    times = [7.5 + frameTime * fromIntegral frameNo | frameNo <- [0 .. 24 :: Int]]
    positions = map spiral [0 .. 19 :: Int]

-- | Twenty lights wound up a cone, like a tree.
spiral :: Int -> Position
spiral lightNo = Position (cos angle * width) (sin angle * width) up
  where
    up = fromIntegral lightNo / 19
    angle = 2.4 * fromIntegral lightNo
    width = 0.9 - 0.7 * up
