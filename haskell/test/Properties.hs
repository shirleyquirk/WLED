-- | Laws about time that should hold for any rhythm, tried on random ones.
module Main (main) where

import Data.Bits (shiftL, (.|.))
import Data.List (sort)
import Encode (float)
import GHC.Float (castWord32ToFloat)
import Light (Light, rgb)
import Pattern
import Program (Limited (..), ProgramError (..), program)
import Reference (Position (..), frames)
import Signal hiding (choose, whole)
import System.Exit (exitFailure)
import Test.QuickCheck

-- Random rhythms -----------------------------------------------------------

-- | How a rhythm is made, so that a failure can be printed.
data Recipe
  = Steps [Maybe Int]
  | Late Rational Recipe
  | Faster Integer Recipe
  | Stack Recipe Recipe
  | Rev Recipe
  | EveryRev Integer Recipe
  | -- | Its events can be longer than a cycle.
    Slower Integer Recipe
  deriving (Show)

cook :: Recipe -> Pattern Int
cook recipe = case recipe of
  Steps slots -> steps slots
  Late wait inner -> late wait (cook inner)
  Faster factor inner -> fast (fromInteger factor) (cook inner)
  Stack one other -> stack [cook one, cook other]
  Rev inner -> rev (cook inner)
  EveryRev count inner -> every count rev (cook inner)
  Slower factor inner -> slow (fromInteger factor) (cook inner)

basic :: Gen Recipe
basic = Steps <$> (choose' (1, 6) >>= flip vectorOf arbitrary)

-- | 'rev' and 'every' need events that end in the cycle they start in, so they come before
-- anything that moves or stretches events. That limit is written down in Pattern.hs.
tidy :: Gen Recipe
tidy = sized grow
  where
    grow size
      | size <= 1 = basic
      | otherwise =
          oneof
            [ basic,
              Faster <$> choose' (1, 4) <*> smaller,
              Stack <$> smaller <*> smaller,
              Rev <$> smaller,
              EveryRev <$> choose' (1, 4) <*> smaller
            ]
      where
        smaller = grow (size `div` 3)

anyRhythm :: Gen Recipe
anyRhythm = oneof [tidy, Late <$> moment <*> tidy, Slower <$> choose' (1, 3) <*> tidy]

moment :: Gen Rational
moment = (\top bottom -> fromInteger top / fromInteger bottom) <$> choose' (-40, 40) <*> choose' (1, 12)

choose' :: (Integral a) => (Integer, Integer) -> Gen a
choose' limits = fromInteger <$> Test.QuickCheck.choose limits

asked :: Pattern Int -> Rational -> Rational -> [(Rational, Rational, Int)]
asked rhythm begin end = sort [(start event, stop event, value event) | event <- query rhythm (Span begin end)]

-- Laws of patterns ---------------------------------------------------------

-- | Cutting a span in two finds the same events, though one that touches both parts comes twice.
cutting :: Property
cutting = forAll ((,) <$> anyRhythm <*> vectorOf 3 moment) $ \(recipe, moments) -> case sort moments of
  [begin, middle, end] ->
    let ask = asked (cook recipe)
        found events event = event `elem` events
        entire = ask begin end
        parts = ask begin middle ++ ask middle end
     in begin < end ==> all (found entire) parts && all (found parts) entire
  _ -> property False

-- | The board keeps one time round, so `cycles` has to be true.
comesRound :: Property
comesRound = forAll ((,,) <$> anyRhythm <*> moment <*> moment) $ \(recipe, begin, long) ->
  let rhythm = cook recipe
      end = begin + abs long
      time' = fromInteger (cycles rhythm)
      later = [(from' + time', to' + time', v) | (from', to', v) <- asked rhythm begin end]
   in asked rhythm (begin + time') (end + time') === later

revTwice :: Property
revTwice = forAll ((,) <$> tidy <*> moment) $ \(recipe, begin) ->
  asked (rev (rev (cook recipe))) begin (begin + 2) === asked (cook recipe) begin (begin + 2)

slowThenFast :: Property
slowThenFast = forAll ((,,) <$> anyRhythm <*> choose' (1, 5) <*> moment) $ \(recipe, factor, begin) ->
  let there = slow (fromInteger factor) (cook recipe)
   in asked (fast (fromInteger factor) there) begin (begin + 2) === asked (cook recipe) begin (begin + 2)

-- Laws of lights -----------------------------------------------------------

grey :: Signal -> Light
grey signal = rgb signal signal signal

-- | A late light now is the light as it was.
lateIsEarlier :: Property
lateIsEarlier = forAll ((,) <$> choose' (0, 80) <*> choose' (0, 16)) $ \(now, wait) ->
  let seconds sixteenths = fromInteger sixteenths / 16
      at when light = concat (frames light 0 [seconds when] [Position 0.3 0.4 0.5])
      light' = grey (sine (time / 3) * play gentle (euclid 3 8))
      gentle = Env {attack = 0.25, decay = 0.25, sustain = 0.5, release = 0.5}
      close a b = abs (a - b) < 1e-9
   in conjoin (zipWith (\a b -> counterexample (show (a, b)) (close a b)) (at now (late (fromInteger wait / 16) light')) (at (now - wait) light'))

floatRoundTrip :: Property
floatRoundTrip = forAll (Test.QuickCheck.choose (-1e6, 1e6)) $ \number ->
  let joined = sum [fromIntegral byte `shiftL` (8 * place) | (byte, place) <- zip (float number) [0 ..]] .|. 0
   in castWord32ToFloat joined === (realToFrac number :: Float)

-- Mistakes are refused, with the reason ------------------------------------

refused :: ProgramError -> Light -> Property
refused problem light = either Just (const Nothing) (program light) === Just problem

mistakes :: Property
mistakes =
  conjoin
    [ refused EnvelopeVariesByLight (grey (play steady {attack = x} (euclid 3 8))),
      refused PhaseSpeedVariesByLight (grey (phase x)),
      refused ReleaseHasNoLimit (grey (play steady {release = sine time} (euclid 3 8))),
      refused (TooBig Phases 17 16) (grey (sum [phase (fromInteger speed / 32) | speed <- [1 .. 17]]))
    ]
  where
    steady = Env {attack = 0.1, decay = 0.1, sustain = 0.5, release = 0.1}

main :: IO ()
main = do
  results <- mapM check laws
  if all isSuccess results then putStrLn "all laws hold" else exitFailure
  where
    check (name, law) = putStr (name ++ ": ") >> quickCheckWithResult stdArgs {maxSuccess = 500} law
    laws =
      [ ("cutting a span in two", cutting),
        ("coming round again", comesRound),
        ("rev twice", revTwice),
        ("slow then fast", slowThenFast),
        ("late is earlier", lateIsEarlier),
        ("floats for the board", floatRoundTrip),
        ("mistakes are refused", mistakes)
      ]
