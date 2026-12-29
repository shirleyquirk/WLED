-- | Turns a finished Light into what the board runs: a list of sums done once a
-- frame, a list done for every light, and the rhythms as short tables. There are no
-- jumps, so the board can check it, and know its cost, before running it.
--
-- Encode.hs writes a program as bytes, and CSource.hs as C.
module Program
  ( Program (..),
    Slot (..),
    Step (..),
    RhythmTable (..),
    Note (..),
    ProgramError (..),
    Limited (..),
    explain,
    program,
    firstFreeSlot,
  )
where

import Data.List (nub, partition, sortOn)
import qualified Data.List as List
import Light (Light (..))
import Pattern (Event (..), Pattern (..), Span (..))
import Signal
import Table (Table)
import qualified Table

-- | Where a number is kept: one for all the lights, or one for each.
data Slot = Shared Int | PerLight Int
  deriving (Eq)

-- | One sum. The first slot is where the answer goes.
data Step
  = UnaryStep Slot UnaryOp Slot
  | BinaryStep Slot BinaryOp Slot Slot
  | -- | Its speed, and which of the phases it is.
    PhaseStep Slot Slot Int
  | -- | Which table, the time, and the envelope.
    PlayStep Slot Int Slot (Envelope Slot)

-- | The shared slots hold the constants, then the time, then the knobs, then `perFrame`'s answers.
data Program = Program
  { constants :: [Double],
    knobs :: [Knob],
    tables :: [RhythmTable],
    phaseCount, sharedCount, perLightCount :: Int,
    perFrame, perLight :: [Step],
    -- | Red, green and blue.
    outputSlots :: [Slot]
  }

-- | One time round a rhythm. `period` is in cycles.
data RhythmTable = RhythmTable {period :: Integer, notes :: [Note]}

data Note = Note {noteStart, noteStop, strength :: Double}

-- | What can be wrong with an effect.
data ProgramError
  = EnvelopeVariesByLight
  | PhaseSpeedVariesByLight
  | ReleaseHasNoLimit
  | -- | What there's too much of, how many it needs, and how many fit.
    TooBig Limited Int Int
  deriving (Eq, Show)

data Limited = SharedNumbers | PerLightNumbers | Phases | Rhythms
  deriving (Eq, Show)

explain :: ProgramError -> String
explain problem = case problem of
  EnvelopeVariesByLight -> "an envelope has to be the same for every light"
  PhaseSpeedVariesByLight -> "a phase needs the same speed for every light: use delay"
  ReleaseHasNoLimit -> "a release needs a limit: use a number, a knob or clamp"
  TooBig what needed most ->
    "too big for one program: it needs " ++ show needed ++ " " ++ describe what ++ ", and " ++ show most ++ " fit"
  where
    describe what = case what of
      SharedNumbers -> "shared numbers"
      PerLightNumbers -> "numbers for each light"
      Phases -> "phases"
      Rhythms -> "rhythms"

-- | The first per-light slots always hold x, y and height.
firstFreeSlot :: Int
firstFreeSlot = 3

program :: Light -> Either ProgramError Program
program light = do
  frameSteps <- concat <$> traverse (stepFor slots) frameSignals
  lightSteps <- concat <$> traverse (stepFor slots) lightSignals
  rhythmTables <- traverse rhythmTable [(rhythm, release envelope) | Play rhythm _ envelope <- map node signals]
  fits
    Program
      { constants = [number | Const number <- map node constantSignals],
        knobs = [it | KnobNode it <- map node knobSignals],
        tables = rhythmTables,
        phaseCount = length phaseSignals,
        sharedCount = length sharedSignals,
        perLightCount = slotCount,
        perFrame = frameSteps,
        perLight = lightSteps,
        outputSlots = map (slotOf slots) outputs
      }
  where
    outputs = map finish [red, green, blue]
    finish channel = rewrite forgetNames (clamp 0 1 (channel light * cover light))
    signals = reach outputs

    -- Sort the signals by when they are worked out.
    varies = variesByLight signals
    (varying, steady) = partition (\signal -> Table.require (ident signal) varies) signals
    (constantSignals, notConstant) = partition isConstant steady
    (knobSignals, notKnob) = partition isKnob notConstant
    frameSignals = filter (not . isNow) notKnob
    lightSignals = filter (not . isPlace) varying
    sharedSignals = constantSignals ++ [time] ++ knobSignals ++ frameSignals

    phaseSignals = [signal | signal <- signals, Phase _ <- [node signal]]
    rhythmSignals = [signal | signal <- signals, Play {} <- [node signal]]

    -- Give each one a place to keep its answer.
    sharedSlots = Table.fromPairs (zip (map ident sharedSignals) (map Shared [0 ..]))
    placeSlots = [(ident signal, PerLight (fromEnum axis)) | signal <- varying, Place axis <- [node signal]]
    knownSlots = List.foldl' (\table (key, slot) -> Table.put key slot table) sharedSlots placeSlots
    (slots, slotCount) = shareSlots knownSlots outputs lightSignals

    stepFor = stepWith varies (numbered phaseSignals) (numbered rhythmSignals)
    numbered these = Table.fromPairs (zip (map ident these) [0 ..])

-- | Names have done their work once an effect is finished.
forgetNames :: Node Signal -> Signal
forgetNames sums = case sums of
  Named _ inner -> inner
  _ -> rebuild sums

isConstant, isKnob, isNow, isPlace :: Signal -> Bool
isConstant signal = case node signal of Const _ -> True; _ -> False
isKnob signal = case node signal of KnobNode _ -> True; _ -> False
isNow signal = case node signal of Now -> True; _ -> False
isPlace signal = case node signal of Place _ -> True; _ -> False

-- | Whether each signal differs from one light to the next: it does if anything it uses does.
variesByLight :: [Signal] -> Table Bool
variesByLight = List.foldl' addSignal Table.empty
  where
    addSignal table signal =
      Table.put (ident signal) (isPlace signal || any (\input -> Table.require (ident input) table) (inputs signal)) table

slotOf :: Table Slot -> Signal -> Slot
slotOf slots signal = Table.require (ident signal) slots

-- | The step for a signal, or none if it needs no work. Takes which signals vary by light, and
-- the numbers of the phases and rhythms.
stepWith :: Table Bool -> Table Int -> Table Int -> Table Slot -> Signal -> Either ProgramError [Step]
stepWith varies phaseNumbers rhythmNumbers slots signal = case node signal of
  Unary op a -> Right [UnaryStep answer op (slot a)]
  Binary op a b -> Right [BinaryStep answer op (slot a) (slot b)]
  Phase speed
    | variesHere speed -> Left PhaseSpeedVariesByLight
    | otherwise -> Right [PhaseStep answer (slot speed) (Table.require (ident signal) phaseNumbers)]
  Play _ clock envelope
    | any variesHere envelope -> Left EnvelopeVariesByLight
    | otherwise -> Right [PlayStep answer (Table.require (ident signal) rhythmNumbers) (slot clock) (fmap slot envelope)]
  -- The player fills these in itself.
  Const _ -> Right []
  Now -> Right []
  Place _ -> Right []
  KnobNode _ -> Right []
  -- 'forgetNames' has already taken these out.
  Named _ _ -> Right []
  where
    answer = slot signal
    slot = slotOf slots
    variesHere input = Table.require (ident input) varies

-- | Give each per-light sum a slot, using one again once nothing later needs what's in it.
-- Also says how many slots that takes.
shareSlots :: Table Slot -> [Signal] -> [Signal] -> (Table Slot, Int)
shareSlots knownSlots outputs signals = (finalSlots, finalCount)
  where
    (finalSlots, _, finalCount) = List.foldl' assign (knownSlots, [], firstFreeSlot) (zip [0 ..] signals)

    assign (slots, free, count) (position, signal) = case finished ++ free of
      reused : stillFree -> (keepIn reused, stillFree, count)
      [] -> (keepIn count, [], count + 1)
      where
        keepIn slot = Table.put (ident signal) (PerLight slot) slots
        finished =
          nub
            [ slot
              | input <- inputs signal,
                PerLight slot <- [slotOf slots input],
                slot >= firstFreeSlot,
                Table.find (ident input) lastUses == Just position,
                ident input `notElem` map ident outputs
            ]

    lastUses :: Table Int
    lastUses = Table.fromPairs [(ident input, position) | (position, signal) <- zip [0 ..] signals, input <- inputs signal]

-- | One time round a rhythm, plus anything from before that may still be ringing.
rhythmTable :: (Rhythm, Signal) -> Either ProgramError RhythmTable
rhythmTable (rhythm, releaseTime) = do
  longestRing <- maybe (Left ReleaseHasNoLimit) Right (upperLimit releaseTime)
  let Pattern count events = rhythmPattern rhythm
      end = fromInteger count
      window = Span (negate (toRational longestRing)) (fromInteger count)
      heard note = noteStart note < end && noteStop note + longestRing > 0
      toNote event = Note (fromRational (start event)) (fromRational (stop event)) (value event)
  Right (RhythmTable count (sortOn noteStart (filter heard (map toNote (events window)))))

-- | The most a signal can ever be, if that's plain from how it's made.
upperLimit :: Signal -> Maybe Double
upperLimit signal = case node signal of
  Const number -> Just number
  KnobNode it -> Just (knobHighest it)
  Named _ inner -> upperLimit inner
  Binary Max a b -> max <$> upperLimit a <*> upperLimit b
  Binary Min a b -> case (upperLimit a, upperLimit b) of
    (Just limitA, Just limitB) -> Just (min limitA limitB)
    (Nothing, limitB) -> limitB
    (limitA, Nothing) -> limitA
  _ -> Nothing

-- | The same limits as board/main/player.h.
fits :: Program -> Either ProgramError Program
fits finished = case [TooBig what needed most | (what, needed, most) <- sizes, needed > most] of
  problem : _ -> Left problem
  [] -> Right finished
  where
    sizes =
      [ (SharedNumbers, sharedCount finished, 224),
        (PerLightNumbers, perLightCount finished, 32),
        (Phases, phaseCount finished, 16),
        (Rhythms, length (tables finished), 16)
      ]
