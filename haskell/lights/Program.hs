-- Turns a finished Light into what the board runs: a list of sums done once a
-- frame, a list done for every light, and the rhythms as short tables. There are no
-- jumps, so the board can check it, and know its cost, before running it.
module Program (Program(..), Show'(..), Pass(..), passes, compile, showBytes, program, bytes) where

import Data.List (partition, sortBy)
import Pattern
import Signal
import Light
import Table

data Where = S Int | V Int deriving Eq        -- the same for every light, or one for each

data Step = Step Int Where [Where] | PlayStep Where Where Int [Where] | LookStep Where [Where] Int Int Bool

-- A show is a list of passes, each its own program. All but the last fill a canvas, in an order
-- where a canvas is ready before anything else looks at it. The last colours the real lights.
data Pass = Pass { size :: Maybe Grid, outputs :: [Signal], called :: [Int] }
newtype Show' = Show' [(Maybe Grid, Program)]

passes :: Layer -> [Pass]
passes layer = reverse (Pass Nothing top [] : snd (foldl visit ([], []) (memories top)))
  where
    Light r g b c = layer (Place (here 0) (here 1) (here 2))
    here i = node (Here i) []
    top = [ clamp 0 1 (v * c) | v <- [r, g, b] ]
    memories ss = [ m | s <- reach ss, Look _ m <- [op s] ]
    visit (seen, done) m
      | name m `elem` seen = (seen, done)
      | otherwise = let cells = tidy (checked m)
                        (seen', done') = foldl visit (name m : seen, done) (memories cells)
                    in (seen', Pass (Just (grid m)) cells (name m) : done')
    tidy cs = map (clamp 0 1) (take 4 cs) ++ drop 4 cs
    -- A canvas or a single value has no light asking, so nothing in it may depend on one.
    checked m
      | grid m == Cells 1, or [ True | s <- reach (cell m), Here _ <- [op s] ] = error "a single value can't depend on the place: use everyLight"
      | grid m /= Lights, or [ True | s <- reach (cell m), Look _ k <- [op s], grid k == Lights ] = error "a canvas can't look at what the lights remember"
      | Diffused _ <- grid m = cell m
      | otherwise = take 4 (cell m ++ repeat 0)

compile :: Layer -> Show'
compile layer = Show' [ (size p, program names (outputs p)) | p <- ps ]
  where ps = passes layer
        names = map called ps

showBytes :: Show' -> [Int]
showBytes (Show' ps) = [83, length ps, 0, 0] ++ concat
  [ [length b `mod` 256, length b `div` 256] ++ kind n ++ b
  | (n, p) <- ps, let b = pad (bytes p) ]
  where kind g = case g of { Nothing -> [0, 0]; Just (Cells n) -> [n, 0]; Just Lights -> [0, 1]; Just (Diffused n) -> [n, 2] }
        pad b = b ++ replicate ((-length b) `mod` 4) 0

data Program = Program
  { consts :: [Double], knobs :: [(String, Double, Double, Double)]
  , tables :: [(Integer, [(Double, Double, Double)])]
  , phases, scalars, vectors :: Int, perFrame, perLight :: [Step], out :: [Where] }

program :: [[Int]] -> [Signal] -> Program
program canvases wanted = Program
  { consts = [ v | Const v <- map op cs ]
  , knobs = [ (n, v, lo, hi) | Knob n v lo hi <- map op ks ]
  , tables = map (table . fst) plays
  , phases = length ps
  , scalars = length fixed + length frame
  , vectors = most'
  , perFrame = map (step homes) frame
  , perLight = lightSteps
  , out = map (at finals) outs }
  where
    outs = rewrite plain wanted
    plain s new = case op s of { Named _ -> head new; Look _ _ -> node (op s) new; _ -> rebuild s new }
    nodes = reach outs
    varies = foldl (\t s -> put (ident s) (isPlace s || isLook s || any (look t) (args s)) t) empty nodes
    isPlace s = case op s of { Here _ -> True; _ -> False }
    look t s = maybe (error "lost a signal") id (find (ident s) t)
    isLook s = case op s of { Look _ _ -> True; _ -> False }
    isConst s = case op s of { Const _ -> True; _ -> False }
    isKnob s = case op s of { Knob _ _ _ _ -> True; _ -> False }
    isNow s = case op s of { Now -> True; _ -> False }

    (lights, still) = partition (look varies) nodes
    (cs, still') = partition isConst still
    (ks, still'') = partition isKnob still'
    frame = filter (not . isNow) still''
    fixed = cs ++ [time] ++ ks
    ps = [ s | s <- nodes, Phase <- [op s] ]
    plays = [ (s, length (args s)) | s <- nodes, Play _ _ <- [op s] ]

    homes = foldl (\t (s, i) -> put (ident s) (S i) t) empty (zip (fixed ++ frame) [0 ..])
    at t s = look t s
    index s xs = length (takeWhile ((/= ident s) . ident) xs)

    step t s = make' (at t s) (map (at t) (args s)) s
    make' d as s = case op s of
      Play _ _ | all (not . look varies) (tail (args s)) -> PlayStep d (head as) (index s (map fst plays)) (tail as)
               | otherwise -> error "an envelope has to be the same for every light"
      Phase | look varies (head (args s)) -> error "a phase needs the same speed for every light: use delay"
            | otherwise -> Step 0 d (as ++ [S (index s ps)])
      Look i m | any (look varies) (drop 2 (args s)) -> error "spots need one size for every light"
               | otherwise -> LookStep d as i (length (takeWhile (/= name m) canvases)) (first m s)
      o -> Step (code o) d as

    -- The player works out all four parts of a spot at once, on the first that's asked for.
    first m s = take 1 [ ident k | k <- lights, Look _ m' <- [op k], name m' == name m, map ident (args k) == map ident (args s) ] == [ident s]

    -- Reuse a slot once nothing later needs it.
    work = filter (not . isPlace) lights
    lastUse = foldl (\t (i, s) -> foldl (\t' a -> put (ident a) i t') t (args s)) empty (zip [0 :: Int ..] work)
    keep = foldl (\t s -> put (ident s) () t) empty outs
    placed = foldl (\t s -> case op s of { Here i -> put (ident s) (V i) t; _ -> t }) homes lights
    (finals, _, most', backwards) = foldl assign (placed, [], 3, []) (zip [0 ..] work)
    lightSteps = reverse backwards
    assign (t, free, top, done) (i, s) =
      let as = map (at t) (args s)
          dead = unique [ v | a <- args s, V v <- [at t a], v > 2, find (ident a) lastUse == Just i
                            , Nothing <- [find (ident a) keep] ]
          pool = dead ++ free
          (v', rest, top') = case pool of { v : vs -> (v, vs, top); [] -> (top, [], top + 1) }
          t' = put (ident s) (V v') t
      in (t', rest, top', make' (V v') as s : done)
    unique = foldr (\v vs -> if v `elem` vs then vs else v : vs) []

-- One time round a rhythm, plus anything from before that may still be ringing.
table :: Signal -> (Integer, [(Double, Double, Double)])
table s = case (op s, args s) of
  (Play _ (Pattern n q), [_, _, _, _, r]) ->
    let ring' = atMost r
        evs = q (Span (negate (toRational ring')) (fromInteger n))
    in (n, sortBy (\(a, _, _) (b, _, _) -> compare a b)
             [ (num a, num b, v) | Event a b v <- evs, num a < fromInteger n, num b + ring' > 0 ])
  _ -> error "not a rhythm"
  where num t = fromRational t :: Double

atMost :: Signal -> Double
atMost s = maybe (error "a release needs a limit: use a number, a knob or clamp") id (limit s)
  where limit a = case (op a, args a) of
          (Const v, _) -> Just v
          (Knob _ _ _ high, _) -> Just high
          (Named _, [b]) -> limit b
          (Max, [b, c]) -> max <$> limit b <*> limit c
          (Min, [b, c]) -> case (limit b, limit c) of
            (Just p, Just q) -> Just (min p q); (Nothing, q) -> q; (p, _) -> p
          _ -> Nothing

code :: Op -> Int
code o = case o of
  Add -> 1; Sub -> 2; Mul -> 3; Div -> 4; Min -> 5; Max -> 6; Above -> 7
  Sine -> 8; Root -> 9; Abs -> 10; Floor -> 11; Noise -> 14
  _ -> error "not a sum"

-- For the board ----------------------------------------------------------------

bytes :: Program -> [Int]
bytes p
  | scalars p > 224 || vectors p > 32 = error "too big for one program"
  | otherwise =
      [ 76, scalars p, vectors p, length (knobs p), phases p, length (tables p), length (consts p), 0 ]
      ++ short (length pf) ++ short (length pl)
      ++ concatMap float (consts p)
      ++ concat [ concatMap float [v, lo, hi] | (_, v, lo, hi) <- knobs p ]
      ++ concat [ float (fromInteger n) ++ short (length es) ++ [0, 0]
                  ++ concat [ concatMap float [a, b, v] | (a, b, v) <- es ] | (n, es) <- tables p ]
      ++ pf ++ pl ++ take 4 (places ++ [0]) ++ (case drop 4 places of { [n] | n < 224 -> [n, 0, 0, 0]; [_] -> error "the shades must be the same all over"; _ -> [] })
  where places = map place (out p)
        pf = concatMap enc (perFrame p)
        pl = concatMap enc (perLight p)
        short n = [n `mod` 256, n `div` 256]
        place (S i) = i
        place (V i) = 224 + i
        enc (Step o d as) = take 4 (o : place d : map place as ++ [0])
        enc (LookStep d [u, v, r, s, w] i n new) = [15, place d, place u, place v, n, i, place r, place s, place w, if new then 1 else 0, 0, 0]
        enc (LookStep d [u, v] i n _) = [13, place d, place u, place v, n, i, 0, 0]
        enc (LookStep d [] i n _) = [13, place d, 224, 224, n, i, 0, 0]
        enc (LookStep _ _ _ _ _) = error "a canvas is flat"
        enc (PlayStep d t n es) = [12, place d, place t, n] ++ map place es

float :: Double -> [Int]
float v
  | m == 0 || e' <= 0 = [0, 0, 0, 0]
  | otherwise = [ fromInteger (bits `div` 256 ^ i `mod` 256) | i <- [0 .. 3 :: Int] ]
  where (m, e) = decodeFloat (realToFrac v :: Float)
        e' = e + 150
        bits = (if m < 0 then 2 ^ (31 :: Int) else 0) + toInteger e' * 2 ^ (23 :: Int) + abs m - 2 ^ (23 :: Int)

