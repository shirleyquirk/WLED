-- | Turns a finished Light into what the board runs: a list of work done once a
-- frame, a list done for every light, and the rhythms as short tables. There are no
-- jumps, so the board can check it, and know its cost, before running it.
--
-- Encode.hs writes a program as bytes, and CSource.hs as C.
module Program
  ( Program (..),
    Slot (..),
    Step (..),
    Operation (..),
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

-- | One operation, and the slot its answer goes in.
data Step = Step {answerSlot :: Slot, operation :: Operation}

data Operation
  = UnaryStep UnaryOp Slot
  | BinaryStep BinaryOp Slot Slot
  | -- | Its speed, and which of the phases it is.
    PhaseStep Slot Int
  | -- | Which table, the time, and the envelope.
    PlayStep Int Slot (Envelope Slot)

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
  | -- | Slowed by a negative amount, so it would never come round.
    RhythmGoesBackwards
  | -- | What there's too much of, how many it needs, and how many fit.
    TooBig Limited Int Int
  deriving (Eq, Show)

data Limited = SharedNumbers | PerLightNumbers | Phases | Rhythms | NotesInARhythm | Steps
  deriving (Eq, Show)

explain :: ProgramError -> String
explain problem = case problem of
  EnvelopeVariesByLight -> "an envelope has to be the same for every light"
  PhaseSpeedVariesByLight -> "a phase needs the same speed for every light: use delay"
  ReleaseHasNoLimit -> "a release needs a limit: use a number, a knob or clamp"
  RhythmGoesBackwards -> "a rhythm can't be slowed by less than 0: to turn it round, use rev"
  TooBig what needed most ->
    "too big for one program: it needs " ++ show needed ++ " " ++ describe what ++ ", and " ++ show most ++ " fit"
  where
    describe what = case what of
      SharedNumbers -> "shared numbers"
      PerLightNumbers -> "numbers for each light"
      Phases -> "phases"
      Rhythms -> "rhythms"
      NotesInARhythm -> "notes in one rhythm"
      Steps -> "steps"

-- | The first per-light slots always hold x, y and height.
firstFreeSlot :: Int
firstFreeSlot = 3

program :: Light -> Either ProgramError Program
program light = do
  frameSteps <- traverse (stepFor layout) (everyFrame schedule)
  lightSteps <- traverse (stepFor layout) (everyLight schedule)
  rhythmTables <- traverse rhythmTable [(rhythm, release envelope) | Play rhythm _ envelope <- map node signals]
  fits
    Program
      { constants = [number | Const number <- map node (constantSignals schedule)],
        knobs = [knobIn | KnobNode knobIn <- map node (knobSignals schedule)],
        tables = rhythmTables,
        phaseCount = length [() | Phase _ <- map node signals],
        sharedCount = length (sharedSignals schedule),
        perLightCount = slotCount layout,
        perFrame = concat frameSteps,
        perLight = concat lightSteps,
        outputSlots = map (slotOf layout) outputs
      }
  where
    outputs = map finish [red, green, blue]
    finish channel = rewrite forgetNames (clamp 0 1 (channel light * cover light))
    signals = reach outputs
    schedule = scheduleOf signals
    layout = layoutOf signals schedule outputs

-- First, when to work each signal out --------------------------------------

data Schedule = Schedule {constantSignals, knobSignals, everyFrame, everyLight :: [Signal]}

scheduleOf :: [Signal] -> Schedule
scheduleOf signals =
  Schedule
    { constantSignals = constantOnes,
      knobSignals = knobOnes,
      everyFrame = filter (not . isNow) others,
      everyLight = filter (not . isPlace) varying
    }
  where
    varies = variesByLight signals
    (varying, steady) = partition (\signal -> Table.require (ident signal) varies) signals
    (constantOnes, notConstant) = partition isConstant steady
    (knobOnes, others) = partition isKnob notConstant

-- | In the order the player keeps them.
sharedSignals :: Schedule -> [Signal]
sharedSignals schedule =
  constantSignals schedule ++ [time] ++ knobSignals schedule ++ everyFrame schedule

-- | Names have done their work once an effect is finished.
forgetNames :: Node Signal -> Signal
forgetNames work = case work of
  Named _ inner -> inner
  _ -> rebuild work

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

-- Then, where to keep each answer -------------------------------------------

data Layout = Layout
  { slots :: Table Slot,
    slotCount :: Int,
    phaseNumbers, rhythmNumbers :: Table Int
  }

layoutOf :: [Signal] -> Schedule -> [Signal] -> Layout
layoutOf signals schedule outputs =
  Layout
    { slots = finalSlots,
      slotCount = finalCount,
      phaseNumbers = numbered [signal | signal <- signals, Phase _ <- [node signal]],
      rhythmNumbers = numbered [signal | signal <- signals, Play {} <- [node signal]]
    }
  where
    (finalSlots, finalCount) = shareSlots knownSlots outputs (everyLight schedule)
    knownSlots = Table.fromPairs (sharedSlots ++ placeSlots)
    sharedSlots = zip (map ident (sharedSignals schedule)) (map Shared [0 ..])
    placeSlots = [(ident signal, PerLight (fromEnum axis)) | signal <- signals, Place axis <- [node signal]]
    numbered these = Table.fromPairs (zip (map ident these) [0 ..])

slotOf :: Layout -> Signal -> Slot
slotOf layout signal = Table.require (ident signal) (slots layout)

-- | The step for a signal, or none if it needs no work.
stepFor :: Layout -> Signal -> Either ProgramError [Step]
stepFor layout signal = case node signal of
  Unary op a -> step (UnaryStep op (slot a))
  Binary op a b -> step (BinaryStep op (slot a) (slot b))
  Phase speed
    | isPerLight (slot speed) -> Left PhaseSpeedVariesByLight
    | otherwise -> step (PhaseStep (slot speed) (numberIn phaseNumbers))
  Play _ clock envelope
    | any (isPerLight . slot) envelope -> Left EnvelopeVariesByLight
    | otherwise -> step (PlayStep (numberIn rhythmNumbers) (slot clock) (fmap slot envelope))
  -- The player fills these in itself.
  Const _ -> Right []
  Now -> Right []
  Place _ -> Right []
  KnobNode _ -> Right []
  -- 'forgetNames' has already taken these out.
  Named _ _ -> Right []
  where
    step work = Right [Step (slot signal) work]
    slot = slotOf layout
    numberIn table = Table.require (ident signal) (table layout)

isPerLight :: Slot -> Bool
isPerLight slot = case slot of
  PerLight _ -> True
  Shared _ -> False

-- | Give each per-light answer a slot, using one again once nothing later needs what's in it.
-- Also says how many slots that takes.
shareSlots :: Table Slot -> [Signal] -> [Signal] -> (Table Slot, Int)
shareSlots knownSlots outputs signals = (finalSlots, finalCount)
  where
    (finalSlots, _, finalCount) = List.foldl' assign (knownSlots, [], firstFreeSlot) (zip [0 ..] signals)

    assign (soFar, free, count) (position, signal) = case finished ++ free of
      reused : stillFree -> (keepIn reused, stillFree, count)
      [] -> (keepIn count, [], count + 1)
      where
        keepIn slot = Table.put (ident signal) (PerLight slot) soFar
        finished =
          nub
            [ slot
              | input <- inputs signal,
                PerLight slot <- [Table.require (ident input) soFar],
                slot >= firstFreeSlot,
                Table.find (ident input) lastUses == Just position,
                ident input `notElem` map ident outputs
            ]

    lastUses :: Table Int
    lastUses = Table.fromPairs [(ident input, position) | (position, signal) <- zip [0 ..] signals, input <- inputs signal]

-- | One time round a rhythm, plus anything from before that may still be ringing.
rhythmTable :: (Rhythm, Signal) -> Either ProgramError RhythmTable
rhythmTable (rhythm, releaseTime)
  | cycles (rhythmPattern rhythm) < 1 = Left RhythmGoesBackwards
  | otherwise = do
      longestRing <- maybe (Left ReleaseHasNoLimit) Right (upperLimit releaseTime)
      let count = cycles (rhythmPattern rhythm)
          end = fromInteger count
          window = Span (negate (toRational longestRing)) (fromInteger count)
          heard note = noteStart note < end && noteStop note + longestRing > 0
          toNote event = Note (fromRational (start event)) (fromRational (stop event)) (value event)
      Right (RhythmTable count (sortOn noteStart (filter heard (map toNote (query (rhythmPattern rhythm) window)))))

-- | The most a signal can ever be, if that's plain from how it's made.
upperLimit :: Signal -> Maybe Double
upperLimit signal = case node signal of
  Const number -> Just number
  KnobNode knobIn -> Just (knobHighest knobIn)
  Binary Max a b -> max <$> upperLimit a <*> upperLimit b
  Binary Min a b -> case (upperLimit a, upperLimit b) of
    (Just limitA, Just limitB) -> Just (min limitA limitB)
    (Nothing, limitB) -> limitB
    (limitA, Nothing) -> limitA
  _ -> Nothing

-- | The same limits as board/main/player.h.
fits :: Program -> Either ProgramError Program
fits compiled = case [TooBig what needed most | (what, needed, most) <- sizes, needed > most] of
  problem : _ -> Left problem
  [] -> Right compiled
  where
    sizes =
      [ (SharedNumbers, sharedCount compiled, 224),
        (PerLightNumbers, perLightCount compiled, 32),
        (Phases, phaseCount compiled, 16),
        (Rhythms, length (tables compiled), 16),
        -- These two are written as 16-bit numbers. A step is at most 8 bytes.
        (NotesInARhythm, maximum (0 : map (length . notes) (tables compiled)), 65535),
        (Steps, max (length (perFrame compiled)) (length (perLight compiled)), 65535 `div` 8)
      ]
