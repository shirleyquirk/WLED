-- | Things that flow: a number that may depend on the time and on which light asks.
--
-- Haskell builds a Signal; it never runs on the board. What reaches the board is the finished
-- list of operations (see Program.hs).
module Signal
  ( -- * Writing effects
    Signal,
    time,
    x,
    y,
    height,
    radius,
    knob,
    named,
    phase,
    wave,
    sine,
    root,
    whole,
    part,
    lower,
    higher,
    above,
    choose,
    clamp,
    range,
    brightest,
    Env,
    Envelope (..),
    play,

    -- * Changing a finished effect from outside
    Changes (..),
    delay,
    hook,
    lateBy,
    slowBy,

    -- * Looking inside, for what turns signals into programs
    ident,
    node,
    Node (..),
    Axis (..),
    UnaryOp (..),
    BinaryOp (..),
    Knob (..),
    Rhythm (..),
    evalUnary,
    evalBinary,
    inputs,
    reach,
    rewrite,
    rebuild,
  )
where

import Data.Foldable (toList)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import qualified Data.List as List
import Data.Maybe (fromMaybe)
import Pattern (InTime (..), Pattern, Time)
import System.IO.Unsafe (unsafePerformIO)
import Table (Table)
import qualified Table

-- What a signal is made of -------------------------------------------------

-- | One operation, and the signals it uses. Two signals with the same 'ident' are the same signal.
data Signal = Signal {ident :: Int, node :: Node Signal}

-- | `input` is what the operation works on: signals here, but their idents while looking for one
-- we already have.
data Node input
  = Const !Double
  | Now
  | Place Axis
  | KnobNode !Knob
  | -- | Grows at the given speed, and never jumps when the speed changes.
    Phase input
  | -- | A handle to hook later. It does nothing by itself.
    Named String input
  | Unary UnaryOp input
  | Binary BinaryOp input input
  | -- | A rhythm, the time to play it at, and its envelope.
    Play Rhythm input (Envelope input)
  deriving (Eq, Functor, Foldable)

data Axis = AxisX | AxisY | AxisHeight
  deriving (Eq, Enum)

data UnaryOp = Sine | Root | Abs | Floor
  deriving (Eq, Show)

data BinaryOp = Add | Sub | Mul | Div | Min | Max | Above
  deriving (Eq, Show)

data Knob = Knob {knobName :: String, knobStart, knobLowest, knobHighest :: !Double}
  deriving (Eq)

-- | How a note swells and fades. `sustain` is a brightness; the others are times.
data Envelope input = Env {attack, decay, sustain, release :: input}
  deriving (Eq, Functor, Foldable)

type Env = Envelope Signal

-- | Patterns are functions, which can't be compared, so each use of 'play' gets a number.
data Rhythm = Rhythm {rhythmId :: Int, rhythmPattern :: Pattern Double}

instance Eq Rhythm where
  a == b = rhythmId a == rhythmId b

inputs :: Signal -> [Signal]
inputs = toList . node

-- Equal operations become one signal, so shared work is done once ----------------

-- | Every signal made so far, sorted into buckets by the idents of their inputs.
type Known = Table [(Node Int, Signal)]

{-# NOINLINE known #-}
known :: IORef (Int, Known)
known = unsafePerformIO (newIORef (0, Table.empty))

-- | The signal for this operation: the one we already have, or a new one.
--
-- It keeps a hidden list, but the only thing that can be seen from outside is which ident a
-- signal gets, and nothing may depend on that except whether two are equal.
{-# NOINLINE intern #-}
intern :: Node Signal -> Signal
intern new = unsafePerformIO $ do
  let shape = fmap ident new
      bucketNo = List.foldl' (\hash i -> (hash * 31 + i) `mod` 65521) 0 shape
  -- Haskell puts work off until it's needed, and making an input can add to `known`. So make
  -- them all before reading it (`seq` means "work this out first"), or we'd write back an old
  -- copy. The numbers inside a node are marked ! so that they are worked out by then too.
  (nextIdent, table) <- bucketNo `seq` readIORef known
  let bucket = fromMaybe [] (Table.find bucketNo table)
  case lookup shape bucket of
    Just existing -> return existing
    Nothing -> do
      let signal = Signal nextIdent new
      writeIORef known (nextIdent + 1, Table.put bucketNo ((shape, signal) : bucket) table)
      return signal

-- Operations, worked out now if everything is already known ----------------------

evalUnary :: UnaryOp -> Double -> Double
evalUnary op a = case op of
  Sine -> sin (2 * pi * a)
  Root -> sqrt (max 0 a)
  Abs -> abs a
  Floor -> fromIntegral (floor a :: Integer)

evalBinary :: BinaryOp -> Double -> Double -> Double
evalBinary op a b = case op of
  Add -> a + b
  Sub -> a - b
  Mul -> a * b
  Div -> if b == 0 then 0 else a / b
  Min -> min a b
  Max -> max a b
  Above -> if a > b then 1 else 0

unary :: UnaryOp -> Signal -> Signal
unary op a = case constant a of
  Just number -> lit (evalUnary op number)
  Nothing -> intern (Unary op a)

binary :: BinaryOp -> Signal -> Signal -> Signal
binary op a b = case (op, constant a, constant b) of
  (_, Just numberA, Just numberB) -> lit (evalBinary op numberA numberB)
  (Add, _, Just 0) -> a
  (Add, Just 0, _) -> b
  (Sub, _, Just 0) -> a
  (Mul, _, Just 1) -> a
  (Mul, Just 1, _) -> b
  (Mul, _, Just 0) -> lit 0
  (Mul, Just 0, _) -> lit 0
  (Div, _, Just divisor) | divisor /= 0 -> binary Mul a (lit (1 / divisor))
  _ -> intern (Binary op a b)

constant :: Signal -> Maybe Double
constant signal = case node signal of
  Const number -> Just number
  _ -> Nothing

lit :: Double -> Signal
lit = intern . Const

-- The language -------------------------------------------------------------

instance Num Signal where
  (+) = binary Add
  (-) = binary Sub
  (*) = binary Mul
  negate a = 0 - a
  abs = unary Abs
  signum a = above a 0 - above 0 a
  fromInteger = lit . fromInteger

-- | Dividing by nothing gives nothing.
instance Fractional Signal where
  (/) = binary Div
  fromRational = lit . fromRational

time, x, y, height, radius :: Signal
time = intern Now
x = intern (Place AxisX)
y = intern (Place AxisY)
height = intern (Place AxisHeight)
radius = root (x * x + y * y)

-- | Something to turn while it runs: its name, where it starts, and its lowest and highest.
knob :: String -> Double -> (Double, Double) -> Signal
knob name begin (lowest, highest) = intern (KnobNode (Knob name begin lowest highest))

-- | Give a signal a handle, for 'hook'.
named :: String -> Signal -> Signal
named name = intern . Named name

-- | Goes up by `speed` every cycle.
phase :: Signal -> Signal
phase speed = intern (Phase speed)

-- | Once round for every 1. 'wave' goes from -1 to 1, 'sine' from 0 to 1.
wave, sine :: Signal -> Signal
wave = unary Sine
sine a = 0.5 + 0.5 * wave a

root, whole, part :: Signal -> Signal
root = unary Root
whole = unary Floor
part a = a - whole a

lower, higher :: Signal -> Signal -> Signal
lower = binary Min
higher = binary Max

-- | 1 where the first is above the second, otherwise 0.
above :: Signal -> Signal -> Signal
above = binary Above

-- | `choose test yes no`: yes where the test is 1, no where it's 0, and a mix between.
choose :: Signal -> Signal -> Signal -> Signal
choose test yes no = no + test * (yes - no)

-- | `clamp lowest highest a`
clamp :: Signal -> Signal -> Signal -> Signal
clamp lowest highest = higher lowest . lower highest

-- | `range low high a`: stretch 0 to 1 so that it goes from low to high.
range :: Signal -> Signal -> Signal -> Signal
range low high a = low + a * (high - low)

brightest :: [Signal] -> Signal
brightest = foldr higher 0

{-# NOINLINE nextRhythm #-}
nextRhythm :: IORef Int
nextRhythm = unsafePerformIO (newIORef 0)

-- | A rhythm as brightness: each note swells and fades as the envelope says.
--
-- Each use keeps its own copy of the rhythm on the board, unless the compiler notices that two are
-- the same. To be sure of sharing one, give it a name with `where`.
{-# NOINLINE play #-}
play :: Env -> Pattern Double -> Signal
play envelope rhythm = unsafePerformIO $ do
  number <- readIORef nextRhythm
  writeIORef nextRhythm (number + 1)
  return (intern (Play (Rhythm number rhythm) time envelope))

-- Changing a finished effect from outside ----------------------------------

-- | Everything the outputs need, each after the ones it uses.
reach :: [Signal] -> [Signal]
reach outputs = reverse (snd (List.foldl' visit (Table.empty, []) outputs))
  where
    visit (seen, done) signal = case Table.find (ident signal) seen of
      Just () -> (seen, done)
      Nothing ->
        let marked = Table.put (ident signal) () seen
            (seenAfter, doneAfter) = List.foldl' visit (marked, done) (inputs signal)
         in (seenAfter, signal : doneAfter)

-- | Build a signal again from the bottom up. The function gets each operation with its new inputs.
--
-- All the parts of a light are done together, so that anything they share stays shared.
rewrite :: (Changes a) => (Node Signal -> Signal) -> a -> a
rewrite remake whatever = changeEach replacement whatever
  where
    replacement signal = Table.require (ident signal) replacements
    replacements = List.foldl' addReplacement Table.empty (reach (signalsIn whatever))
    addReplacement table signal =
      Table.put (ident signal) (remake (fmap (\input -> Table.require (ident input) table) (node signal))) table

-- | Make an operation from its parts, simplifying again as the new inputs may allow it.
rebuild :: Node Signal -> Signal
rebuild operation = case operation of
  Unary op a -> unary op a
  Binary op a b -> binary op a b
  _ -> intern operation

-- | Use another clock. `at` is what the time becomes, and `speedup` is how fast that runs.
retime :: (Changes a) => (Signal -> Signal) -> Signal -> a -> a
retime at speedup = rewrite $ \operation -> case operation of
  Now -> at time
  -- Exact for a steady speed; the board does not remember old speeds.
  Phase speed -> phase (speed * speedup) + speed * (at time - time * speedup)
  _ -> rebuild operation

-- | Take over a knob, or change a named signal, in an effect that's already written.
hook :: (Changes a) => String -> (Signal -> Signal) -> a -> a
hook name change = rewrite $ \operation -> case operation of
  KnobNode found
    | knobName found == name ->
        clamp (lit (knobLowest found)) (lit (knobHighest found)) (change (intern operation))
  Named itsName inner | itsName == name -> named itsName (change inner)
  _ -> rebuild operation

-- | Anything made of signals: one signal, or the colours of a light.
class Changes a where
  signalsIn :: a -> [Signal]
  changeEach :: (Signal -> Signal) -> a -> a

instance Changes Signal where
  signalsIn signal = [signal]
  changeEach change = change

instance InTime Signal where
  late = lateBy
  slow = slowBy

-- | What 'late' and 'slow' do for anything made of signals.
lateBy, slowBy :: (Changes a) => Time -> a -> a
lateBy wait = delay (fromRational wait)
slowBy factor = retime (* speedup) speedup
  where
    speedup = fromRational (1 / factor)

-- | Like 'late', but each light can be a different amount late.
delay :: (Changes a) => Signal -> a -> a
delay wait = retime (subtract wait) 1
