-- | The same operations as plain C, to compare with the player.
module CSource (cSource) where

import Data.List (intercalate)
import Program
import Signal (BinaryOp (..), Envelope (..), UnaryOp (..))
import Table (Table)
import qualified Table

cSource :: String -> Program -> String
cSource name compiled =
  unlines $
    zipWith (tableLine name) [0 ..] (tables compiled)
      ++ ["static void " ++ name ++ "_c(" ++ intercalate ", " parameters ++ ") {"]
      ++ zipWith declareShared [0 ..] (map number (constants compiled) ++ ["now"] ++ knobNames)
      ++ map (("  const float " ++) . statement) (perFrame compiled)
      ++ ["  float " ++ concatMap (\slot -> slotName (PerLight slot) ++ ", ") ownSlots ++ "unused; (void)unused;"]
      ++ ["  for (int i = 0; i < n; i++, o += 3) {"]
      ++ map (("    " ++) . statement) (perLight compiled)
      ++ zipWith outputLine [0 ..] (outputSlots compiled)
      ++ ["  }", "}"]
  where
    parameters =
      ["const float *px", "const float *py", "const float *ph", "int n", "float now", "float dt"]
        ++ ["const float *knob", "float *phase", "uint8_t *o"]
    statement = stepStatement name (Table.fromPairs (zip [0 ..] (tables compiled)))
    knobNames = ["knob[" ++ show knobNo ++ "]" | knobNo <- [0 .. length (knobs compiled) - 1]]
    ownSlots = [firstFreeSlot .. perLightCount compiled - 1]
    declareShared slot initial = "  const float " ++ slotName (Shared slot) ++ " = " ++ initial ++ ";"

tableLine :: String -> Int -> RhythmTable -> String
tableLine name tableNo table =
  "static const float " ++ tableName name tableNo ++ "[] = {" ++ concatMap noteText (notes table) ++ "};"
  where
    noteText note = concatMap ((++ ",") . number) [noteStart note, noteStop note, strength note]

outputLine :: Int -> Slot -> String
outputLine channelNo slot = "    o[" ++ show channelNo ++ "] = (uint8_t)(" ++ slotName slot ++ " * 255.0f + 0.5f);"

stepStatement :: String -> Table RhythmTable -> Step -> String
stepStatement name rhythmTables (Step answer work) = slotName answer ++ " = " ++ expression ++ ";"
  where
    expression = case work of
      UnaryStep op a -> unaryText op (slotName a)
      BinaryStep op a b -> binaryText op (slotName a) (slotName b)
      PhaseStep speed phaseNo -> "(phase[" ++ show phaseNo ++ "] += " ++ slotName speed ++ " * dt)"
      PlayStep tableNo clock envelope -> playText tableNo clock envelope
    playText tableNo clock (Env attackSlot decaySlot sustainSlot releaseSlot) =
      let table = Table.require tableNo rhythmTables
       in call "play" $
            [tableName name tableNo, show (length (notes table)), show (period table)]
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
