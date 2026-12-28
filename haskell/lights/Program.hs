-- Turns a finished Light into what the board runs: a list of sums done once a
-- frame, a list done for every light, and the rhythms as short tables. There are no
-- jumps, so the board can check it, and know its cost, before running it.
module Program (Program(..), program, bytes, cSource) where

import Data.List (partition, sortBy)
import Pattern
import Signal
import Light
import Table

data Where = S Int | V Int deriving Eq        -- the same for every light, or one for each

data Step = Step Int Where [Where] | PlayStep Where Where Int [Where]

data Program = Program
  { consts :: [Double], knobs :: [(String, Double, Double, Double)]
  , tables :: [(Integer, [(Double, Double, Double)])]
  , phases, scalars, vectors :: Int, perFrame, perLight :: [Step], out :: [Where] }

program :: Light -> Program
program (Light r g b c) = Program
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
    outs = rewrite plain [ clamp 0 1 (v * c) | v <- [r, g, b] ]
    plain s new = case op s of { Named _ -> head new; _ -> rebuild s new }
    nodes = reach outs
    varies = foldl (\t s -> put (ident s) (isPlace s || any (look t) (args s)) t) empty nodes
    isPlace s = case op s of { Place _ -> True; _ -> False }
    look t s = maybe (error "lost a signal") id (find (ident s) t)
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
      o -> Step (code o) d as

    -- Reuse a slot once nothing later needs it.
    work = filter (not . isPlace) lights
    lastUse = foldl (\t (i, s) -> foldl (\t' a -> put (ident a) i t') t (args s)) empty (zip [0 :: Int ..] work)
    keep = foldl (\t s -> put (ident s) () t) empty outs
    placed = foldl (\t s -> case op s of { Place i -> put (ident s) (V i) t; _ -> t }) homes lights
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
  Sine -> 8; Root -> 9; Abs -> 10; Floor -> 11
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
      ++ pf ++ pl ++ map place (out p) ++ [0]
  where pf = concatMap enc (perFrame p)
        pl = concatMap enc (perLight p)
        short n = [n `mod` 256, n `div` 256]
        place (S i) = i
        place (V i) = 224 + i
        enc (Step o d as) = take 4 (o : place d : map place as ++ [0])
        enc (PlayStep d t n es) = [12, place d, place t, n] ++ map place es

float :: Double -> [Int]
float v
  | m == 0 || e' <= 0 = [0, 0, 0, 0]
  | otherwise = [ fromInteger (bits `div` 256 ^ i `mod` 256) | i <- [0 .. 3 :: Int] ]
  where (m, e) = decodeFloat (realToFrac v :: Float)
        e' = e + 150
        bits = (if m < 0 then 2 ^ (31 :: Int) else 0) + toInteger e' * 2 ^ (23 :: Int) + abs m - 2 ^ (23 :: Int)

-- For comparison: the same sums as plain C ----------------------------------------

cSource :: String -> Program -> String
cSource name p = unlines $
  [ "static const float " ++ name ++ "_t" ++ show i ++ "[] = {" ++ concat [ f v ++ "," | (a, b, c) <- es, v <- [a, b, c] ] ++ "};"
  | (i, (_, es)) <- zip [0 :: Int ..] (tables p) ] ++
  [ "static void " ++ name ++ "_c(const float *px, const float *py, const float *ph, int n, float now, float dt, const float *knob, float *phase, uint8_t *o) {" ] ++
  [ "  const float s" ++ show i ++ " = " ++ f v ++ ";" | (i, v) <- zip [0 :: Int ..] (consts p) ] ++
  [ "  const float s" ++ show nc ++ " = now;" ] ++
  [ "  const float s" ++ show (nc + 1 + i) ++ " = knob[" ++ show i ++ "];" | i <- [0 .. length (knobs p) - 1] ] ++
  map (("  const float " ++) . stmt) (perFrame p) ++
  [ "  float " ++ concat [ "v" ++ show i ++ ", " | i <- [3 .. vectors p - 1] ] ++ "unused; (void)unused;" ] ++
  [ "  for (int i = 0; i < n; i++, o += 3) {" ] ++
  map (("    " ++) . stmt) (perLight p) ++
  [ "    o[" ++ show i ++ "] = (uint8_t)(" ++ nm w ++ " * 255.0f + 0.5f);" | (i, w) <- zip [0 :: Int ..] (out p) ] ++
  [ "  }", "}" ]
  where
    nc = length (consts p)
    f v = "(float)" ++ show v
    nm (S i) = "s" ++ show i
    nm (V 0) = "px[i]"; nm (V 1) = "py[i]"; nm (V 2) = "ph[i]"
    nm (V i) = "v" ++ show i
    stmt (PlayStep d t n es) = nm d ++ " = play(" ++ name ++ "_t" ++ show n ++ ", " ++ show (length (snd (tables p !! n)))
      ++ ", " ++ show (fst (tables p !! n)) ++ ", " ++ nm t ++ concatMap ((", " ++) . nm) es ++ ");"
    stmt (Step 0 d [a, S i]) = nm d ++ " = (phase[" ++ show i ++ "] += " ++ nm a ++ " * dt);"
    stmt (Step o d as) = nm d ++ " = " ++ expr o (map nm as) ++ ";"
    expr o [a, b] = case o of
      1 -> a ++ " + " ++ b; 2 -> a ++ " - " ++ b; 3 -> a ++ " * " ++ b
      _ -> (["divide", "lower", "higher", "above"] !! (o - 4)) ++ "(" ++ a ++ ", " ++ b ++ ")"
    expr o [a] = (["wave", "root", "fabsf", "whole"] !! (o - 8)) ++ "(" ++ a ++ ")"
    expr _ _ = error "not a sum"
