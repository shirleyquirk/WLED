-- | The same sums as plain C, to compare with the player.
module CSource (cSource) where

import Data.List (intercalate)
import Program
import Signal (BinaryOp (..), Envelope (..), UnaryOp (..))

cSource :: String -> Program -> String
cSource name finished =
  unlines $
    zipWith (tableLine name) [0 ..] (tables finished)
      ++ ["static void " ++ name ++ "_c(const float *px, const float *py, const float *ph, int n, float now, float dt, const float *knob, float *phase, uint8_t *o) {"]
      ++ zipWith declareShared [0 ..] (map number (constants finished) ++ ["now"] ++ knobNames)
      ++ map (("  const float " ++) . statement) (perFrame finished)
      ++ ["  float " ++ concatMap (\slot -> slotName (PerLight slot) ++ ", ") ownSlots ++ "unused; (void)unused;"]
      ++ ["  for (int i = 0; i < n; i++, o += 3) {"]
      ++ map (("    " ++) . statement) (perLight finished)
      ++ zipWith outputLine [0 ..] (outputSlots finished)
      ++ ["  }", "}"]
  where
    statement = stepStatement name (tables finished)
    knobNames = ["knob[" ++ show knobNo ++ "]" | knobNo <- [0 .. length (knobs finished) - 1]]
    ownSlots = [firstFreeSlot .. perLightCount finished - 1]
    declareShared slot initial = "  const float " ++ slotName (Shared slot) ++ " = " ++ initial ++ ";"

tableLine :: String -> Int -> RhythmTable -> String
tableLine name tableNo table =
  "static const float " ++ tableName name tableNo ++ "[] = {" ++ concatMap noteText (notes table) ++ "};"
  where
    noteText note = concatMap ((++ ",") . number) [noteStart note, noteStop note, strength note]

outputLine :: Int -> Slot -> String
outputLine channelNo slot = "    o[" ++ show channelNo ++ "] = (uint8_t)(" ++ slotName slot ++ " * 255.0f + 0.5f);"

stepStatement :: String -> [RhythmTable] -> Step -> String
stepStatement name rhythmTables step = case step of
  UnaryStep answer op a -> assign answer (unaryText op (slotName a))
  BinaryStep answer op a b -> assign answer (binaryText op (slotName a) (slotName b))
  PhaseStep answer speed phaseNo -> assign answer ("(phase[" ++ show phaseNo ++ "] += " ++ slotName speed ++ " * dt)")
  PlayStep answer tableNo clock envelope -> assign answer (playText tableNo clock envelope)
  where
    assign answer expression = slotName answer ++ " = " ++ expression ++ ";"
    playText tableNo clock (Env attackSlot decaySlot sustainSlot releaseSlot) =
      call "play" $
        [tableName name tableNo]
          ++ concat [[show (length (notes table)), show (period table)] | table <- take 1 (drop tableNo rhythmTables)]
          ++ map slotName [clock, attackSlot, decaySlot, sustainSlot, releaseSlot]

binaryText :: BinaryOp -> String -> String -> String
binaryText op a b = case op of
  Add -> a ++ " + " ++ b
  Sub -> a ++ " - " ++ b
  Mul -> a ++ " * " ++ b
  Div -> call "divide" [a, b]
  Min -> call "lower" [a, b]
  Max -> call "higher" [a, b]
  Above -> call "above" [a, b]

unaryText :: UnaryOp -> String -> String
unaryText op a = case op of
  Sine -> call "wave" [a]
  Root -> call "root" [a]
  Abs -> call "fabsf" [a]
  Floor -> call "whole" [a]

call :: String -> [String] -> String
call function arguments = function ++ "(" ++ intercalate ", " arguments ++ ")"

number :: Double -> String
number value = "(float)" ++ show value

tableName :: String -> Int -> String
tableName name tableNo = name ++ "_t" ++ show tableNo

slotName :: Slot -> String
slotName slot = case slot of
  Shared shared -> "s" ++ show shared
  PerLight 0 -> "px[i]"
  PerLight 1 -> "py[i]"
  PerLight 2 -> "ph[i]"
  PerLight own -> "v" ++ show own
