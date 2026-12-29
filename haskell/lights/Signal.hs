-- Things that flow: a number that may depend on the time and on which light asks.
-- Haskell builds a Signal; it never runs on the board. What reaches the board is
-- the finished list of sums (see Program.hs).
module Signal where

import Data.IORef
import System.IO.Unsafe (unsafePerformIO)
import Pattern
import Table

data Op
  = Const Double | Now | Here Int             -- Here: where the question is asked, as 0, 1, 2
  | Knob String Double Double Double          -- name, start value, lowest, highest
  | Phase                                     -- grows at the given speed, never jumps
  | Named String
  | Add | Sub | Mul | Div | Min | Max | Above | Sine | Root | Abs | Floor
  | Noise                                     -- smooth and random, 0 to 1, over a plane
  | Play Int (Pattern Double)                 -- time, attack, decay, sustain, release
  | Look Int Memory                           -- one of up to four values in a memory; on a canvas, at two places, or five for spots: places, size, soft, swell

-- Values kept from one tick to the next: where they are, and how to work out each one. That may
-- look at any memory, including its own last tick.
data Memory = Memory { name :: [Int], grid :: Grid, cell :: [Signal] }
data Grid = Cells Int | Lights | Diffused Int deriving Eq    -- a square canvas this many across, one for every light,
                                              -- or a canvas in fewer shades, where the fifth cell says how many

data Signal = Signal { ident :: Int, op :: Op, args :: [Signal] }

-- Equal sums become one node, so shared work is done once. ------------------

key :: Op -> (Int, [Double], String)
key o = case o of
  Const x -> (0, [x], ""); Now -> (1, [], ""); Here i -> (2, [fromIntegral i], "")
  Knob n a b c -> (3, [a, b, c], n); Phase -> (4, [], ""); Named n -> (5, [], n)
  Add -> (6, [], ""); Sub -> (7, [], ""); Mul -> (8, [], ""); Div -> (9, [], "")
  Min -> (10, [], ""); Max -> (11, [], ""); Above -> (12, [], ""); Sine -> (13, [], "")
  Root -> (14, [], ""); Abs -> (15, [], ""); Floor -> (16, [], "")
  Play n _ -> (17, [fromIntegral n], ""); Noise -> (18, [], "")
  Look i m -> (19, map fromIntegral (i : name m), "")

type Known = Table [((Int, [Double], String), [Int], Signal)]

{-# NOINLINE known #-}
known :: IORef (Int, Known)
known = unsafePerformIO (newIORef (0, empty))

{-# NOINLINE node #-}
node :: Op -> [Signal] -> Signal
node o xs = unsafePerformIO $ do
  let ids = map ident xs
      k@(tag, _, _) = key o
      slot = foldl (\h i -> (h * 31 + i) `mod` 65521) tag ids
      -- Worked out before the table is read, as working it out may add to the table.
      ready = case o of { Look _ m -> sum (name m) + sum ids; _ -> sum ids }
  (n, table) <- ready `seq` readIORef known
  let bucket = maybe [] id (find slot table)
  case [ s | (k', ids', s) <- bucket, ids' == ids, k' == k ] of
    s : _ -> return s
    []    -> do let s = Signal n o xs
                writeIORef known (n + 1, put slot ((k, ids, s) : bucket) table)
                return s

{-# NOINLINE fresh #-}
fresh :: IORef Int
fresh = unsafePerformIO (newIORef 0)

-- Two memories worked out the same way always hold the same values, so they are one memory. Without
-- this, asking a picture for its colour twice could make two, depending on the Haskell compiler.
{-# NOINLINE memories #-}
memories :: IORef [((Int, [Int]), Memory)]
memories = unsafePerformIO (newIORef [])

{-# NOINLINE same #-}
same :: Memory -> Memory
same m = unsafePerformIO $ do
  let itself s new = case op s of
        Look i k | name k == name m -> node (Look i k { name = [-1] }) new
        _ -> rebuild s new
      ids = map ident (rewrite itself (cell m))
      key' = (case grid m of { Cells n -> n; Lights -> 0; Diffused n -> -n }, ids)
  known' <- sum ids `seq` readIORef memories
  case lookup key' known' of
    Just m' -> return m'
    Nothing -> do writeIORef memories ((key', m) : known')
                  return m

-- Working out what is already known -----------------------------------------

arith :: Op -> [Double] -> Maybe Double
arith o xs = case (o, xs) of
  (Add, [a, b]) -> Just (a + b); (Sub, [a, b]) -> Just (a - b)
  (Mul, [a, b]) -> Just (a * b); (Div, [a, b]) -> Just (if b == 0 then 0 else a / b)
  (Min, [a, b]) -> Just (min a b); (Max, [a, b]) -> Just (max a b)
  (Above, [a, b]) -> Just (if a > b then 1 else 0)
  (Sine, [a]) -> Just (sin (2 * pi * a)); (Root, [a]) -> Just (sqrt (max 0 a))
  (Abs, [a]) -> Just (abs a); (Floor, [a]) -> Just (fromIntegral (floor a :: Integer))
  _ -> Nothing

make :: Op -> [Signal] -> Signal
make o xs
  | Just cs <- mapM constant xs, Just y <- arith o cs = lit y
  | otherwise = case (o, xs, map constant xs) of
      (Add, [a, _], [_, Just 0]) -> a
      (Add, [_, b], [Just 0, _]) -> b
      (Sub, [a, _], [_, Just 0]) -> a
      (Mul, [a, _], [_, Just 1]) -> a
      (Mul, [_, b], [Just 1, _]) -> b
      (Mul, _, [_, Just 0])      -> lit 0
      (Mul, _, [Just 0, _])      -> lit 0
      (Div, [a, _], [_, Just c]) | c /= 0 -> make Mul [a, lit (1 / c)]
      _ -> node o xs

constant :: Signal -> Maybe Double
constant s = case op s of { Const x -> Just x; _ -> Nothing }

lit :: Double -> Signal
lit x = node (Const x) []

-- The language ----------------------------------------------------------------

instance Num Signal where
  a + b = make Add [a, b]
  a - b = make Sub [a, b]
  a * b = make Mul [a, b]
  negate a = 0 - a
  abs a = make Abs [a]
  signum a = above a 0 - above 0 a
  fromInteger = lit . fromInteger

instance Fractional Signal where
  a / b = make Div [a, b]                     -- dividing by nothing gives nothing
  fromRational = lit . fromRational

time :: Signal
time = node Now []

noise :: Signal -> Signal -> Signal
noise u v = node Noise [u, v]

knob :: String -> Double -> (Double, Double) -> Signal
knob name begin (low, high) = node (Knob name begin low high) []

named :: String -> Signal -> Signal           -- a handle to hook later
named n a = node (Named n) [a]

phase, wave, root, whole, part, sine :: Signal -> Signal
phase speed = node Phase [speed]
wave a  = make Sine [a]                       -- once round for every 1
root a  = make Root [a]
whole a = make Floor [a]
part a  = a - whole a
sine a  = 0.5 + 0.5 * wave a

lower, higher, above :: Signal -> Signal -> Signal
lower a b  = make Min [a, b]
higher a b = make Max [a, b]
above a b  = make Above [a, b]                -- 1 or 0

choose :: Signal -> Signal -> Signal -> Signal
choose test a b = b + test * (a - b)

clamp, range :: Signal -> Signal -> Signal -> Signal
clamp low high = higher low . lower high
range low high a = low + a * (high - low)

brightest :: [Signal] -> Signal
brightest = foldr higher 0

data Env = Env { attack, decay, sustain, release :: Signal }

{-# NOINLINE play #-}
play :: Env -> Pattern Double -> Signal
play (Env a d s r) p = unsafePerformIO $ do
  n <- newName
  return (node (Play n p) [time, a, d, s, r])

newName :: IO Int
newName = do
  n <- readIORef fresh
  writeIORef fresh (n + 1)
  return n

-- Changing a finished effect from outside --------------------------------------

-- Every node the outputs need, each after the ones it uses.
reach :: [Signal] -> [Signal]
reach outs = reverse (snd (foldl visit (empty, []) outs))
  where visit (seen, done) s = case find (ident s) seen of
          Just () -> (seen, done)
          Nothing -> let (seen', done') = foldl visit (put (ident s) () seen, done) (args s)
                     in (seen', s : done')

rewrite :: (Signal -> [Signal] -> Signal) -> [Signal] -> [Signal]
rewrite f outs = map (look table) outs
  where table = foldl (\t s -> put (ident s) (f s (map (look t) (args s))) t) empty (reach outs)
        look t s = maybe (error "lost a signal") id (find (ident s) t)

retime :: (Signal -> Signal) -> Signal -> [Signal] -> [Signal]
retime at speedup = rewrite $ \s new -> case op s of
  Now   -> at time
  -- Exact for a steady speed; the board does not remember old speeds.
  Phase -> let v = head new in node Phase [v * speedup] + v * (at time - time * speedup)
  Look _ _ -> error "a memory holds only its last tick, so it can't be moved in time: move what goes into it"
  _     -> rebuild s new

rebuild :: Signal -> [Signal] -> Signal
rebuild s new = case op s of
  o | null (args s) -> s
    | otherwise     -> make o new

hookAll :: Int -> String -> (Signal -> Signal) -> [Signal] -> [Signal]
hookAll tag name' f = rewrite $ \s new -> case op s of
  Knob n _ low high | n == name' -> clamp (lit low) (lit high) (f s)
  Named n | n == name' -> node (Named n) [f (head new)]
  -- Hooks reach inside canvases too. The changed canvas gets a name of its own.
  Look i m -> node (Look i m { name = tag : name m, cell = hookAll tag name' f (cell m) }) new
  _ -> rebuild s new

-- One signal, or the three colours of a light: anything made of signals.
class Changes a where
  change :: ([Signal] -> [Signal]) -> a -> a

instance Changes Signal where
  change f s = head (f [s])

instance Changes b => Changes (a -> b) where
  change f g = change f . g

instance InTime Signal where
  late d = change (retime (subtract (fromRational d)) 1)
  slow k = change (retime (* fromRational (1 / k)) (fromRational (1 / k)))

delay :: Changes a => Signal -> a -> a        -- each light a different amount late
delay d = change (retime (subtract d) 1)

-- Hook a knob, or any value that was given a name. Taking the knob itself means a typing
-- mistake is caught; hookNamed takes a string, so there it isn't.
hook :: Changes a => Signal -> (Signal -> Signal) -> a -> a
hook target = case op target of
  Knob n _ _ _ -> hookNamed n
  Named n      -> hookNamed n
  _            -> error "only a knob or a named value can be hooked"

{-# NOINLINE hookNamed #-}
hookNamed :: Changes a => String -> (Signal -> Signal) -> a -> a
hookNamed name' f = change (hookAll (unsafePerformIO newName) name' f)
