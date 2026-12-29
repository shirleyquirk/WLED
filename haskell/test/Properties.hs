-- | What the pattern functions mean, by example. Then laws about time that should hold for any
-- rhythm, tried on random ones.
module Main (main) where

import Data.Bits (shiftL)
import Data.List (sort)
import Encode (float)
import GHC.Float (castWord32ToFloat)
import Light (Light, rgb)
import Pattern
import Program (Limited (..), Note (..), Program (..), ProgramError (..), RhythmTable (..), program)
import Reference (Position (..), frames)
import Signal hiding (choose, whole)
import System.Exit (exitFailure)
import Test.QuickCheck hiding (tables)

-- What each function means, by example: read this first --------------------

-- | What starts in the first two cycles, and when.
begins :: (Ord a) => Pattern a -> [(Rational, a)]
begins rhythm = sort [(start event, value event) | event <- query rhythm (Span 0 2), start event >= 0, start event < 2]

examples :: Property
examples =
  conjoin
    [ begins (steps [Just 'a', Nothing]) === [(0, 'a'), (1, 'a')],
      begins ab === [(0, 'a'), (1 / 2, 'b'), (1, 'a'), (3 / 2, 'b')],
      begins (rev ab) === [(0, 'b'), (1 / 2, 'a'), (1, 'b'), (3 / 2, 'a')],
      begins (every 2 rev ab) === [(0, 'a'), (1 / 2, 'b'), (1, 'b'), (3 / 2, 'a')],
      -- A note that runs over the end of its cycle runs over the start once it's turned round.
      spans (rev (late (3 / 4) half)) (Span 0 0) === [(-1 / 4, 1 / 4)],
      -- Three cycles long, and still there when we ask about its middle.
      spans (every 1 id (slow 3 a)) (Span (3 / 2) (5 / 3)) === [(0, 3)],
      spans (every 1 (slow 3) a) (Span (5 / 2) (8 / 3)) === [(0, 3)],
      longest (stack [a, slow 3 b]) === 3,
      spans (rev (slow 3 a)) (Span (-3 / 2) (-5 / 4)) === [(-2, 1)],
      begins (late (1 / 4) a) === [(1 / 4, 'a'), (5 / 4, 'a')],
      begins (slow 2 ab) === [(0, 'a'), (1, 'b')],
      begins (fast 2 a) === [(0, 'a'), (1 / 2, 'a'), (1, 'a'), (3 / 2, 'a')],
      begins (stack [a, b]) === [(0, 'a'), (0, 'b'), (1, 'a'), (1, 'b')],
      map fst (begins (euclid 3 8)) === [0, 3 / 8, 6 / 8, 1, 11 / 8, 14 / 8],
      -- Layers of 2 and 3 cycles come round together after 6.
      cycles (stack [slow 2 a, slow 3 b]) === 6,
      -- Asking about a single moment finds what starts there, but not what stops there.
      map value (query ab (Span (1 / 2) (1 / 2))) === "b",
      map stop (query a (Span 0 0)) === [1]
    ]
  where
    a = steps [Just 'a']
    b = steps [Just 'b']
    ab = steps [Just 'a', Just 'b']
    half = steps [Just 'a', Nothing]
    spans rhythm window = [(start event, stop event) | event <- query rhythm window]

signalExamples :: Property
signalExamples =
  conjoin
    [ -- Half way up at the start, and a quarter more each cycle.
      at 1 rising === [0.5],
      at 1 (late 1 rising) === [0.25],
      at 1 (slow 2 rising) === [0.375],
      -- A phase that is slowed or late goes on as it was, at a steady speed.
      at 1 (slow 2 (0.5 + phase 0.25)) === [0.625],
      at 1 (late 1 (0.5 + phase 0.25)) === [0.5],
      -- A hook can't push a knob past its ends.
      at 1 (hook "size" (const 5) (knob "size" 0.1 (0, 0.75))) === [0.75]
    ]
  where
    rising = 0.25 + time / 4
    -- What one light shows. A frame lasts one cycle, so a phase grows by its speed.
    at now signal = concatMap (take 1) (frames (grey signal) 1 [now] [Position 0 0 0])

-- | A rhythm made inside a hook is stored once, though all three colours use it.
sharedByColours :: Property
sharedByColours = either (const (-1)) (length . tables) (program hooked) === 1
  where
    hooked = hook "size" (\size -> play steady {sustain = size} (euclid 3 8)) (rgb size' (size' * x) (size' * y))
    size' = knob "size" 0.5 (0, 1)

-- | Working out this number makes signals of its own, which must not end up with the same ident.
ownIdents :: Property
ownIdents = property (number `seq` (number `notElem` map ident (reach [inner])))
  where
    -- Asked for first, so that the signals inside are made while this one is.
    number = ident counted
    counted = fromIntegral (length (reach [inner])) :: Signal
    inner = root (x * 3.25 + y * 7.5)

-- Random rhythms -----------------------------------------------------------

-- | How a rhythm is made, so that a failure can be printed.
data Recipe
  = Slots [Maybe Int]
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
  Slots slots -> steps slots
  Late wait inner -> late wait (cook inner)
  Faster factor inner -> fast (fromInteger factor) (cook inner)
  Stack one other -> stack [cook one, cook other]
  Rev inner -> rev (cook inner)
  EveryRev count inner -> every count rev (cook inner)
  Slower factor inner -> slow (fromInteger factor) (cook inner)

basic :: Gen Recipe
basic = Slots <$> (choose' (1, 6) >>= flip vectorOf arbitrary)

-- | Rhythms whose notes all end in the cycle they start in.
tidy :: Gen Recipe
tidy = sized (grow [])

-- | Any rhythm: its notes can be longer than a cycle, or run over into the next one.
anyRhythm :: Gen Recipe
anyRhythm = sized (grow [\inner -> Late <$> moment <*> inner, \inner -> Slower <$> choose' (1, 3) <*> inner])

-- | A recipe of about this size, from the usual ingredients and some extra ones.
grow :: [Gen Recipe -> Gen Recipe] -> Int -> Gen Recipe
grow extras size
  | size <= 1 = basic
  | otherwise =
      oneof
        ( [ basic,
            Faster <$> choose' (1, 4) <*> smaller,
            Stack <$> smaller <*> smaller,
            Rev <$> smaller,
            EveryRev <$> choose' (1, 4) <*> smaller
          ]
            ++ map ($ smaller) extras
        )
  where
    smaller = grow extras (size `div` 3)

moment :: Gen Rational
moment = (\top bottom -> fromInteger top / fromInteger bottom) <$> choose' (-40, 40) <*> choose' (1, 12)

choose' :: (Integral a) => (Integer, Integer) -> Gen a
choose' limits = fromInteger <$> Test.QuickCheck.choose limits

asked :: Pattern Int -> Rational -> Rational -> [(Rational, Rational, Int)]
asked rhythm begin end = sort [(start event, stop event, value event) | event <- query rhythm (Span begin end)]

-- Laws of patterns ---------------------------------------------------------

-- | Asking about less time finds the same events, apart from those that don't touch it.
narrowing :: Property
narrowing = forAll ((,) <$> anyRhythm <*> vectorOf 4 moment) $ \(recipe, moments) -> case sort moments of
  [wideBegin, begin, end, wideEnd] ->
    let touching (from', to', _) = from' <= end && to' > begin
     in asked (cook recipe) begin end === filter touching (asked (cook recipe) wideBegin wideEnd)
  _ -> property False

-- | 'rev' and 'every' trust `longest` to say how far away to look.
longestIsTrue :: Property
longestIsTrue = forAll ((,) <$> anyRhythm <*> moment) $ \(recipe, begin) ->
  let rhythm = cook recipe
      lengths = [stop event - start event | event <- query rhythm (Span begin (begin + 4))]
   in counterexample (show (longest rhythm, lengths)) (all (<= longest rhythm) lengths)

-- | The board keeps one time round, so `cycles` has to be true.
comesRound :: Property
comesRound = forAll ((,,) <$> anyRhythm <*> moment <*> moment) $ \(recipe, begin, long) ->
  let rhythm = cook recipe
      end = begin + abs long
      period' = fromInteger (cycles rhythm)
      later = [(from' + period', to' + period', v) | (from', to', v) <- asked rhythm begin end]
   in asked rhythm (begin + period') (end + period') === later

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
      lateNow = at now (late (fromInteger wait / 16) light')
      earlier = at (now - wait) light'
   in counterexample (show (lateNow, earlier)) (and (zipWith close lateNow earlier))

floatRoundTrip :: Property
floatRoundTrip = forAll (Test.QuickCheck.choose (-1e6, 1e6)) $ \number ->
  let joined = sum [fromIntegral byte `shiftL` (8 * place) | (byte, place) <- zip (float number) [0 ..]]
   in castWord32ToFloat joined === (realToFrac number :: Float)

-- | Too small to be a normal float.
tinyIsZero :: Property
tinyIsZero = conjoin [float 1e-40 === [0, 0, 0, 0], float 0 === [0, 0, 0, 0]]

-- Mistakes are refused, with the reason ------------------------------------

refused :: ProgramError -> Light -> Property
refused problem light = either Just (const Nothing) (program light) === Just problem

mistakes :: Property
mistakes =
  conjoin
    [ refused EnvelopeVariesByLight (grey (play steady {attack = x} (euclid 3 8))),
      refused PhaseSpeedVariesByLight (grey (phase x)),
      refused ReleaseHasNoLimit (grey (play steady {release = sine time} (euclid 3 8))),
      refused RhythmGoesBackwards (grey (play steady (slow (-1) (euclid 3 8)))),
      refused (TooBig Phases 17 16) (grey (sum [phase (small number) | number <- [1 .. 17]])),
      refused (TooBig Rhythms 17 16) (grey (sum [play steady (euclid 1 count) | count <- [1 .. 17]])),
      refused (TooBig NotesInARhythm 90001 65535) (grey (play steady (every 30000 rev (euclid 3 8)))),
      tooBig SharedNumbers (grey (sum [knob (show number) 0 (0, 1) | number <- [1 .. 120 :: Int]])),
      -- Products of two places, all needed again at the end.
      tooBig PerLightNumbers (grey (sum (map (* time) crowd) + foldr higher 0 crowd))
    ]
  where
    small number = fromInteger number / 32
    crowd = [wave (x * small number) | number <- [1 .. 40]]

tooBig :: Limited -> Light -> Property
tooBig what light = case program light of
  Left (TooBig found _ _) -> found === what
  Left other -> counterexample (show other) False
  Right _ -> counterexample "accepted" False

-- | The longest a note can ring decides how far back the table has to look.
ringsFor :: Signal -> [Double]
ringsFor ringTime = either (const []) (concatMap (map noteStart . notes) . tables) (program (grey light))
  where
    light = play steady {release = ringTime} (steps [Just 1])

releaseLimits :: Property
releaseLimits =
  conjoin
    [ ringsFor 0.5 === [-1, 0],
      ringsFor (lower (sine time) 1.5) === [-2, -1, 0],
      ringsFor (lower (knob "a" 1 (0, 1.5)) (knob "b" 1 (0, 0.5))) === [-1, 0],
      ringsFor (higher (knob "a" 1 (0, 1.5)) (knob "b" 1 (0, 0.5))) === [-2, -1, 0]
    ]

steady :: Env
steady = Env {attack = 0.1, decay = 0.1, sustain = 0.5, release = 0.1}

main :: IO ()
main = do
  results <- mapM check laws
  if all isSuccess results then putStrLn "all laws hold" else exitFailure
  where
    check (name, law) = putStr (name ++ ": ") >> quickCheckWithResult stdArgs {maxSuccess = 500} law
    laws =
      [ ("what patterns mean", examples),
        ("what signals mean", signalExamples),
        ("colours share a rhythm", sharedByColours),
        ("different signals stay different", ownIdents),
        ("asking about less time", narrowing),
        ("the longest is the longest", longestIsTrue),
        ("coming round again", comesRound),
        ("rev twice", revTwice),
        ("slow then fast", slowThenFast),
        ("late is earlier", lateIsEarlier),
        ("floats for the board", floatRoundTrip),
        ("tiny floats are 0", tinyIsZero),
        ("how long notes ring", releaseLimits),
        ("mistakes are refused", mistakes)
      ]
