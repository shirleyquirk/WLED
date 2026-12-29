-- | The plain meaning of a light, worked out the slow way, to check the board against.
module Reference (Position (..), frames) where

import qualified Data.List as List
import Data.Maybe (fromMaybe)
import Light (Light (..))
import Pattern (Event (..), Pattern (..), Span (..))
import Signal
import Table (Table)
import qualified Table

-- | Where a light is: across, along, and how high.
data Position = Position {atX, atY, atHeight :: Double}

-- | One list for each frame: red, green and blue for the first light, then the next. `frameTime` is how long a frame lasts, and all
-- times are in cycles.
frames :: Light -> Double -> [Double] -> [Position] -> [[Double]]
frames light frameTime times positions = zipWith frame times phasesByFrame
  where
    outputs = [clamp 0 1 (channel light * cover light) | channel <- [red, green, blue]]
    signals = reach outputs
    frame now phases = concatMap (colours now phases) positions
    colours now phases position =
      let answers = evaluate signals now phases position
       in [Table.require (ident output) answers | output <- outputs]
    phasesByFrame = drop 1 (scanl (advancePhases signals frameTime) Table.empty times)

-- | Each phase grows by its speed. A speed is the same for every light, so any position will do.
advancePhases :: [Signal] -> Double -> Table Double -> Double -> Table Double
advancePhases signals frameTime before now = List.foldl' advance Table.empty signals
  where
    advance after signal = case node signal of
      Phase speed ->
        let grown = phaseSoFar before signal + frameTime * speedOf after speed
         in Table.put (ident signal) grown after
      _ -> after
    speedOf after speed = Table.require (ident speed) (evaluate signals now after (Position 0 0 0))

phaseSoFar :: Table Double -> Signal -> Double
phaseSoFar phases signal = fromMaybe 0 (Table.find (ident signal) phases)

-- | What every signal is worth at one moment, for one light.
evaluate :: [Signal] -> Double -> Table Double -> Position -> Table Double
evaluate signals now phases position = List.foldl' addValue Table.empty signals
  where
    addValue values signal = Table.put (ident signal) (valueOf values signal) values
    valueOf values signal = case node signal of
      Const number -> number
      Now -> now
      Place AxisX -> atX position
      Place AxisY -> atY position
      Place AxisHeight -> atHeight position
      KnobNode knobIn -> knobStart knobIn
      Phase _ -> phaseSoFar phases signal
      Named _ inner -> valueAt inner
      Unary op a -> evalUnary op (valueAt a)
      Binary op a b -> evalBinary op (valueAt a) (valueAt b)
      Play rhythm clock envelope -> loudest (rhythmPattern rhythm) (valueAt clock) (fmap valueAt envelope)
      where
        valueAt input = Table.require (ident input) values

-- | How bright a rhythm is at one moment. Where notes overlap, the brightest wins.
loudest :: Pattern Double -> Double -> Envelope Double -> Double
loudest rhythm now envelope = maximum (0 : map brightness (query rhythm recent))
  where
    -- Notes that were let go may still be ringing.
    recent = Span (toRational (now - release envelope)) (toRational now)
    brightness note =
      let held = fromRational (stop note - start note)
          age = now - fromRational (start note)
       in value note * level envelope held age

-- | How far a note has swelled, from how long it's held and how long ago it began.
level :: Envelope Double -> Double -> Double -> Double
level envelope held age
  | age < 0 = 0
  | age < held = whileHeld age
  | otherwise = whileHeld held * max 0 (1 - (age - held) / release envelope)
  where
    whileHeld since
      | since < attack envelope = since / attack envelope
      | otherwise = max (sustain envelope) (1 - (1 - sustain envelope) * (since - attack envelope) / decay envelope)
