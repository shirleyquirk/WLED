-- | Writes programs.h for the board, and expected.txt for board/check.c to compare with.
module Main (main) where

import CSource (cSource)
import Effects (effects)
import Encode (bytes)
import Light (Light)
import Program (Program (..), explain, firstFreeSlot, program)
import Reference (Position (..), frames)
import System.Exit (exitFailure)

main :: IO ()
main = case traverse build effects of
  Left problem -> putStrLn problem >> exitFailure
  Right built -> do
    writeFile "programs.h" (concatMap (uncurry headerEntry) built ++ everyMacro (map fst built))
    writeFile "expected.txt" (unlines (concatMap (expectedRows . snd) effects))
    mapM_ (putStrLn . uncurry summary) built

build :: (String, Light) -> Either String (String, Program)
build (name, light) = case program light of
  Left problem -> Left (name ++ ": " ++ explain problem)
  Right finished -> Right (name, finished)

headerEntry :: String -> Program -> String
headerEntry name finished =
  cSource name finished
    ++ ("static const uint8_t " ++ name ++ "_b[] __attribute__((aligned(4))) = {")
    ++ concatMap ((++ ",") . show) (bytes finished)
    ++ "};\n"

everyMacro :: [String] -> String
everyMacro names = "#define EVERY(X) " ++ concat ["X(" ++ name ++ ") " | name <- names] ++ "\n"

summary :: String -> Program -> String
summary name finished =
  concat
    [ name ++ ": ",
      show (length (bytes finished)) ++ " bytes, ",
      show (length (perFrame finished)) ++ " sums a frame, ",
      show (length (perLight finished)) ++ " a light, ",
      show (perLightCount finished - firstFreeSlot) ++ " slots"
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
