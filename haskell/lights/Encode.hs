-- | A program as the bytes the board reads. board/main/player.c is the other half.
module Encode (bytes, float) where

import Program
import Signal (BinaryOp (..), Envelope (..), Knob (..), UnaryOp (..))

bytes :: Program -> [Int]
bytes compiled =
  header
    ++ short (length frameCode)
    ++ short (length lightCode)
    ++ concatMap float (constants compiled)
    ++ concatMap knobBytes (knobs compiled)
    ++ concatMap tableBytes (tables compiled)
    ++ frameCode
    ++ lightCode
    ++ map slotByte (outputSlots compiled)
    ++ [0]
  where
    frameCode = concatMap stepBytes (perFrame compiled)
    lightCode = concatMap stepBytes (perLight compiled)
    header =
      [ 76, -- the letter L, so the board can tell it's a light
        sharedCount compiled,
        perLightCount compiled,
        length (knobs compiled),
        phaseCount compiled,
        length (tables compiled),
        length (constants compiled),
        0
      ]

knobBytes :: Knob -> [Int]
knobBytes knob = concatMap float [knobStart knob, knobLowest knob, knobHighest knob]

tableBytes :: RhythmTable -> [Int]
tableBytes table =
  float (fromInteger (period table)) ++ short (length (notes table)) ++ [0, 0] ++ concatMap noteBytes (notes table)
  where
    noteBytes note = concatMap float [noteStart note, noteStop note, strength note]

-- | Always a whole number of 4 bytes: what to do, where the answer goes, and what it works on.
stepBytes :: Step -> [Int]
stepBytes (Step answer work) = case work of
  PhaseStep speed phaseNo -> [0, slotByte answer, slotByte speed, phaseNo]
  BinaryStep op a b -> [binaryCode op, slotByte answer, slotByte a, slotByte b]
  UnaryStep op a -> [unaryCode op, slotByte answer, slotByte a, 0]
  PlayStep tableNo clock (Env attackSlot decaySlot sustainSlot releaseSlot) ->
    [12, slotByte answer, slotByte clock, tableNo]
      ++ map slotByte [attackSlot, decaySlot, sustainSlot, releaseSlot]

binaryCode :: BinaryOp -> Int
binaryCode op = case op of
  Add -> 1
  Sub -> 2
  Mul -> 3
  Div -> 4
  Min -> 5
  Max -> 6
  Above -> 7

unaryCode :: UnaryOp -> Int
unaryCode op = case op of
  Sine -> 8
  Root -> 9
  Abs -> 10
  Floor -> 11

slotByte :: Slot -> Int
slotByte (Shared slot) = slot
slotByte (PerLight slot) = 224 + slot

-- | Two bytes, low one first.
short :: Int -> [Int]
short number = [number `mod` 256, number `div` 256]

-- | A 32-bit float, low byte first. Too small for a normal float becomes 0.
--
-- Done by hand so that MicroHs gives the same bytes as GHC. 'decodeFloat' gives a whole number of
-- 24 bits and an exponent. A stored float leaves out the top bit, which is always 1, and adds
-- 127 to the exponent (150 here, as our whole number is 23 bits further up).
float :: Double -> [Int]
float number
  | mantissa == 0 || storedExponent <= 0 = [0, 0, 0, 0]
  | otherwise = [fromInteger (allBits `div` 256 ^ byteNo `mod` 256) | byteNo <- [0 .. 3 :: Int]]
  where
    (mantissa, exponent2) = decodeFloat (realToFrac number :: Float)
    storedExponent = exponent2 + 150
    allBits = signBit + toInteger storedExponent * topBit + abs mantissa - topBit
    signBit = if mantissa < 0 then 2 ^ (31 :: Int) else 0
    topBit = 2 ^ (23 :: Int)
