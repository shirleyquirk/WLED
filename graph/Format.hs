{-# LANGUAGE LambdaCase, NoFieldSelectors, OverloadedRecordDot #-}
-- | The graph as bytes: what a page sends to a board. `format.md` describes it.
--
-- One list of steps. A step is a sum or a node, and uses only steps before it. `table` says what each kind of step
-- holds, and writing, reading and listing all follow it.
module Format (save, load, list, Sent (..), KnobInfo (..)) where

import Control.Monad.State.Strict
import Data.Bits (shiftL, shiftR, testBit, (.&.), (.|.))
import qualified Data.ByteString as Bytes
import qualified Data.ByteString.Builder as B
import qualified Data.ByteString.Lazy as Lazy
import Data.List (elemIndex, intercalate)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Data.Text.Encoding as Text
import Data.Word (Word32, Word8)
import GHC.Float (castWord32ToFloat, double2Float, float2Double)

import Graph

-- | Everything a board is sent.
data Sent = Sent { ticks :: Int, knobs :: [KnobInfo], palettes :: [Colours], steps :: [Step], output :: Int }

data KnobInfo = KnobInfo { name :: String, start, low, high :: Double }
  deriving (Eq, Ord)

data Step = Step { code :: Int, holds :: [Held] }
  deriving (Eq, Ord)

-- | A step's number, a fraction, or a whole number.
data Held = Of Int | Real Float | Whole Int
  deriving (Eq, Ord)

-- | What a step gives, or is given.
data Kind = Number | Grid | Shape | Places | Lights
  deriving (Eq, Show)

data Slot
  = Earlier [Kind]     -- ^ a step before this one, of one of these kinds
  | Later              -- ^ a grid after this one: how a loop closes
  | Fraction
  | Count Int Int      -- ^ a whole number between these
  | Shift              -- ^ a whole number that may be below 0
  | Part [Field]
  | KnobNumber
  | PaletteNumber

table :: Map.Map Int (String, Kind, [Slot])
table = Map.fromList
  [ (1, ("const", Number, [Fraction])), (2, ("time", Number, [])), (3, ("knob", Number, [KnobNumber]))
  , (4, ("each", Number, [Earlier [Grid, Places], Part [X ..]]))
  , (5, ("beside", Number, [Earlier [Grid], Shift, Shift, Part [X ..]]))
  , (6, ("inside", Number, [Part [X, Y]]))
  , (7, ("plus", Number, [one, one])), (8, ("minus", Number, [one, one])), (9, ("times", Number, [one, one]))
  , (10, ("divide", Number, [one, one])), (11, ("larger", Number, [one, one]))
  , (12, ("size", Number, [one])), (13, ("sign", Number, [one])), (14, ("wave", Number, [one])), (15, ("root", Number, [one]))
  , (16, ("clamp", Number, [Fraction, Fraction, one])), (17, ("quantise", Number, [Count 2 256, one]))
  , (18, ("pick", Number, [PaletteNumber, Part [Red ..], one]))
  , (32, ("cells", Grid, [side, side])), (33, ("fill", Grid, [Earlier [Grid], one, one, one, one]))
  , (34, ("diffuse", Grid, [Count 2 256, Earlier [Grid]])), (35, ("draw", Grid, [side, side, Earlier [Shape]]))
  , (36, ("before", Grid, [side, side, Later])), (37, ("lighten", Grid, [Earlier [Grid], Earlier [Grid]]))
  , (38, ("dim", Grid, [one, Earlier [Grid]]))
  , (39, ("stamp", Shape, [Count 0 1, one, one, one, one, one, one, one]))
  , (40, ("place", Places, [])), (41, ("look", Lights, [one, one, Earlier [Grid, Shape]]))
  , (42, ("over", Lights, [Earlier [Lights], Earlier [Lights]])) ]
  where one = Earlier [Number]
        side = Count 1 255

codeOf :: String -> Int
codeOf wanted = head [ code | (code, (name, _, _)) <- Map.toList table, name == wanted ]

-- Writing ----------------------------------------------------------------------------------

data Writing = Writing { made :: [Step], known :: Map.Map Step Int, wires :: Map.Map Wire Int, knobsMet :: [KnobInfo], palettesMet :: [Colours] }

-- | The bytes for a graph. Only what the output needs is written, and a sum that turns up twice is written once.
save :: Int -> (Wire, Nodes) -> Either String Bytes.ByteString
save ticks (out, nodes) = do
  let needed = reach [out] Set.empty
      empty = Writing { made = [], known = Map.empty, wires = Map.empty, knobsMet = [], palettesMet = [] }
  done <- execStateT (mapM_ (\(w, n) -> writeNode w n.op) (filter ((`Set.member` needed) . fst) (Map.toAscList nodes))) empty
  let close = \case { Step code [w, h, Of wire] | code == codeOf "before" -> Step code [w, h, Of (done.wires Map.! wire)]; step -> step }
  pure (encode Sent { ticks = ticks, knobs = done.knobsMet, palettes = done.palettesMet
                     , steps = map close (reverse done.made), output = done.wires Map.! out })
  where
    reach [] seen = seen
    reach (w : ws) seen | w `Set.member` seen = reach ws seen
                        | otherwise = reach (wiresOf ((nodes Map.! w).op) ++ ws) (Set.insert w seen)

wiresOf :: Op -> [Wire]
wiresOf op = case op of
  Cells _ _ -> []
  Fill g c -> g : colour c
  Diffuse _ g -> [g]
  Stamp _ (Point x y) r c -> concatMap number [x, y, r] ++ colour c
  Draw _ _ s -> [s]
  Before _ _ g -> [g]
  Lighten a b -> [a, b]
  Dim k g -> g : number k
  Place -> []
  Look (Point x y) s -> s : concatMap number [x, y]
  Over a b -> [a, b]
  Keep n -> number n
  where
    colour (Colour r g b a) = concatMap number [r, g, b, a]
    number n = case n of { Each w _ -> [w]; Beside w _ _ _ -> [w]; Sum _ ns -> concatMap number ns; Kept w _ -> [w]; _ -> [] }

type Write = StateT Writing (Either String)

writeNode :: Wire -> Op -> Write ()
writeNode w (Keep n) = number n >>= \case
  Of i -> modify (\s -> s { wires = Map.insert w i s.wires })
  _ -> pure ()
writeNode w op = do
  step <- case op of
    Cells wide high -> pure (Step (codeOf "cells") [Whole wide, Whole high])
    Fill g c -> Step (codeOf "fill") <$> ((:) <$> wire g <*> colour c)
    Diffuse shades g -> (\g' -> Step (codeOf "diffuse") [Whole (round shades), g']) <$> wire g
    Draw wide high s -> (\s' -> Step (codeOf "draw") [Whole wide, Whole high, s']) <$> wire s
    Before wide high g -> pure (Step (codeOf "before") [Whole wide, Whole high, Of g])
    Lighten a b -> Step (codeOf "lighten") <$> mapM wire [a, b]
    Dim k g -> Step (codeOf "dim") <$> sequence [number k, wire g]
    Stamp overlap (Point x y) r c -> (\ns c' -> Step (codeOf "stamp") (Whole (case overlap of { Brightest -> 0; OnTop -> 1 }) : ns ++ c')) <$> mapM number [x, y, r] <*> colour c
    Place -> pure (Step (codeOf "place") [])
    Look (Point x y) s -> Step (codeOf "look") <$> sequence [number x, number y, wire s]
    Over a b -> Step (codeOf "over") <$> mapM wire [a, b]
  i <- add step
  modify (\s -> s { wires = Map.insert w i s.wires })
  where
    colour (Colour r g b a) = mapM number [r, g, b, a]

wire :: Wire -> Write Held
wire g = gets (\s -> Of (s.wires Map.! g))

add :: Step -> Write Int
add step = state (\s -> let i = length s.made in (i, s { made = step : s.made }))

number :: Number -> Write Held
number whole = case whole of
  Kept w _ -> wire w
  _ -> sums whole
  where
    sums n = do
      step <- case n of
        Const v -> (\v' -> Step (codeOf "const") [v']) <$> real v
        Time -> pure (Step (codeOf "time") [])
        Knob name start (low, high) -> (\k -> Step (codeOf "knob") [Whole k]) <$> knobNumber KnobInfo { name = name, start = start, low = low, high = high }
        Each g part -> (\g' -> Step (codeOf "each") [g', field part]) <$> wire g
        Beside g across up part -> (\g' -> Step (codeOf "beside") [g', Whole across, Whole up, field part]) <$> wire g
        Inside part -> pure (Step (codeOf "inside") [field part])
        Kept {} -> error "a kept number isn't a step"
        Sum rule ns -> do
          ns' <- mapM number ns
          (name, extra) <- case rule of
            Plus -> pure ("plus", []); Minus -> pure ("minus", []); Times -> pure ("times", []); Divide -> pure ("divide", [])
            Larger -> pure ("larger", []); Size -> pure ("size", []); Sign -> pure ("sign", []); Wave -> pure ("wave", []); Root -> pure ("root", [])
            Clamp low high -> (,) "clamp" <$> mapM real [low, high]
            Quantise k -> pure ("quantise", [Whole k])
            Pick colours part -> (\p -> ("pick", [Whole p, field part])) <$> paletteNumber colours
          pure (Step (codeOf name) (extra ++ ns'))
      gets (\s -> Map.lookup step s.known) >>= \case
        Just i -> pure (Of i)
        Nothing -> do
          i <- add step
          modify (\s -> s { known = Map.insert step i s.known })
          pure (Of i)
    field = Whole . fromEnum
    real v | isNaN v || isInfinite v = lift (Left "a number that isn't finite")
           | otherwise = pure (Real (double2Float v))
    knobNumber k = do
      met <- gets (.knobsMet)
      case [ (i, k') | (i, k') <- zip [0 ..] met, k'.name == k.name ] of
        (i, k') : _ | k' == k -> pure i
                    | otherwise -> lift (Left ("two different knobs are called " ++ k.name))
        [] -> length met <$ modify (\s -> s { knobsMet = met ++ [k] })
    paletteNumber colours = do
      met <- gets (.palettesMet)
      maybe (length met <$ modify (\s -> s { palettesMet = met ++ [colours] })) pure (elemIndex colours met)

magic :: [Word8]
magic = [0x50, 0x54, 0x43, 0x48, 1]   -- "PTCH", version 1

encode :: Sent -> Bytes.ByteString
encode p = Lazy.toStrict . B.toLazyByteString $
  foldMap B.word8 magic <> B.word8 (fromIntegral p.ticks)
  <> counted (\k -> text k.name <> foldMap real [k.start, k.low, k.high]) p.knobs
  <> counted (counted (\(r, g, b) -> foldMap real [r, g, b])) p.palettes
  <> whole (length p.steps) <> mconcat (zipWith step [0 ..] p.steps)
  <> whole p.output
  where
    counted f xs = whole (length xs) <> foldMap f xs
    text s = let bytes = Text.encodeUtf8 (Text.pack s) in whole (Bytes.length bytes) <> B.byteString bytes
    real = B.floatLE . double2Float
    step i (Step code holds) = let (_, _, slots) = table Map.! code in B.word8 (fromIntegral code) <> mconcat (zipWith (held i) slots holds)
    held i slot h = case (slot, h) of
      (Later, Of j) -> whole (j - i)
      (_, Of j) -> whole (i - j)
      (_, Real v) -> B.floatLE v
      (Shift, Whole n) -> whole (if n < 0 then -2 * n - 1 else 2 * n)
      (_, Whole n) -> whole n

-- | Seven bits a byte, smallest first. The top bit says there's more.
whole :: Int -> B.Builder
whole n | n < 128 = B.word8 (fromIntegral n)
        | otherwise = B.word8 (fromIntegral (n .&. 127) .|. 128) <> whole (n `shiftR` 7)

-- Reading ----------------------------------------------------------------------------------

type Reading = StateT Bytes.ByteString (Either String)

stop :: String -> Reading a
stop = lift . Left

-- | The graph in some bytes, or what's wrong with them. Whatever this accepts can be run.
load :: Bytes.ByteString -> Either String (Sent, (Wire, Nodes))
load bytes = do
  patch <- evalStateT (decode <* (get >>= \rest -> unless (Bytes.null rest) (stop "there's more after the end"))) bytes
  nodes <- rebuild patch
  pure (patch, (patch.output, nodes))

byte :: Reading Word8
byte = get >>= maybe (stop "it ends too soon") (\(b, rest) -> b <$ put rest) . Bytes.uncons

wholeUpTo :: Int -> Reading Int
wholeUpTo most = go 0 0
  where go shift n = do
          b <- byte
          let n' = n .|. (fromIntegral (b .&. 127) `shiftL` shift)
          when (n' > most || shift > 21) (stop "a number is too big")
          if testBit b 7 then go (shift + 7) n' else pure n'

float :: Reading Float
float = do
  bytes <- replicateM 4 byte
  let v = castWord32ToFloat (foldr (\b n -> n `shiftL` 8 .|. fromIntegral b) (0 :: Word32) bytes)
  if isNaN v || isInfinite v then stop "a number isn't finite" else pure v

decode :: Reading Sent
decode = do
  start <- replicateM 4 byte
  unless (start == take 4 magic) (stop "this isn't a patch")
  version <- byte
  unless (version == last magic) (stop ("this is version " ++ show version ++ ", and only version 1 can be read"))
  ticks <- fromIntegral <$> byte
  when (ticks == 0) (stop "it never ticks")
  knobs <- counted 64 $ do
    size <- wholeUpTo 64
    name <- Bytes.pack <$> replicateM size byte
    start' <- real
    low <- real
    high <- real
    unless (low <= start' && start' <= high) (stop "a knob starts outside its range")
    unless (Bytes.isValidUtf8 name) (stop "a knob's name isn't UTF-8")
    pure KnobInfo { name = Text.unpack (Text.decodeUtf8 name), start = start', low = low, high = high }
  palettes <- counted 32 (counted 32 ((,,) <$> real <*> real <*> real))
  when (any ((< 2) . length) palettes) (stop "a palette needs two colours")
  count <- wholeUpTo 4096
  (_, steps) <- foldM (\(kinds, done) i -> (\(kind, s) -> (Map.insert i kind kinds, s : done)) <$> step (length knobs) (length palettes) count kinds i) (Map.empty, []) [0 .. count - 1]
  output <- wholeUpTo 4096
  let patch = Sent { ticks = ticks, knobs = knobs, palettes = palettes, steps = reverse steps, output = output }
  unless (output < count && kindOf (patch.steps !! output) == Lights) (stop "the output isn't lights")
  pure patch
  where
    real = float2Double <$> float
    counted most f = wholeUpTo most >>= \n -> replicateM n f
    step knobs palettes count kinds i = do
      code <- fromIntegral <$> byte
      (_, kind, slots) <- maybe (stop (at i ("kind " ++ show code ++ " isn't known here"))) pure (Map.lookup code table)
      holds <- mapM (slot knobs palettes count kinds i) slots
      pure (kind, Step code holds)
    slot knobs palettes count kinds i s = case s of
      Earlier allowed -> do
        back <- wholeUpTo 4096
        case Map.lookup (i - back) kinds of
          Just kind | kind `elem` allowed -> pure (Of (i - back))
                    | otherwise -> stop (at i ("it needs " ++ intercalate " or " (map show allowed) ++ ", and got " ++ show kind))
          Nothing -> stop (at i "it uses a step that isn't before it")
      Later -> do
        on <- wholeUpTo 4096
        if on > 0 && i + on < count then pure (Of (i + on)) else stop (at i "its loop doesn't close")
      Fraction -> Real <$> float
      Count low high -> between i low high
      Shift -> (\n -> Whole (if odd n then negate (n `div` 2) - 1 else n `div` 2)) <$> wholeUpTo 16
      Part parts -> do
        n <- wholeUpTo 4
        if toEnum n `elem` parts then pure (Whole n) else stop (at i "it has no such part")
      KnobNumber -> between i 0 (knobs - 1)
      PaletteNumber -> between i 0 (palettes - 1)
    between i low high = do
      n <- wholeUpTo 4096
      if n >= low && n <= high then pure (Whole n) else stop (at i (show n ++ " is out of range"))

at :: Int -> String -> String
at i what = "step " ++ show i ++ ": " ++ what

kindOf :: Step -> Kind
kindOf s = let (_, kind, _) = table Map.! s.code in kind

-- | How many values a number has at once, and which nodes it makes sense in.
data Spread = Spread { many :: Maybe Many, isInside, isBeside :: Bool }

data Many = PerCell Int Int | PerLight
  deriving Eq

instance Show Many where
  show = \case { PerCell w h -> show w ++ " x " ++ show h ++ " cells"; PerLight -> "the lights" }

-- | The nodes, once everything that kinds alone don't say has been checked.
rebuild :: Sent -> Either String Nodes
rebuild patch = do
  (numbers, sizes, nodes) <- foldM one (Map.empty, Map.empty, Map.empty) (zip [0 ..] patch.steps)
  _ <- pure numbers
  sequence_ [ unless (Map.lookup g sizes == Just (PerCell w h)) (Left (at i "its loop comes back a different size"))
            | (i, Node { op = Before w h g }) <- Map.toList nodes ]
  pure nodes
  where
    one (numbers, sizes, nodes) (i, Step code holds) =
      let (name, kind, _) = table Map.! code
          bad = Left . at i
          number j = fst (numbers Map.! j)
          size j = sizes Map.! j
          part = toEnum
          together js = foldM meet (Spread { many = Nothing, isInside = False, isBeside = False }) [ snd (numbers Map.! j) | j <- js ]
          meet a b = do
            m <- case (a.many, b.many) of
              (Just x, Just y) | x /= y -> bad ("it mixes " ++ show x ++ " with " ++ show y)
              (x, y) -> pure (maybe y Just x)
            pure Spread { many = m, isInside = a.isInside || b.isInside, isBeside = a.isBeside || b.isBeside }
          -- Numbers that must be the same everywhere, or one for each of these.
          fits what js = do
            s <- together js
            when s.isInside (bad "only a stamp's colour can use a place inside it")
            maybe (pure ()) (\m -> unless (m == what) (bad ("it needs one number for each of " ++ show what ++ ", and got " ++ show m))) s.many
            pure s
          plain s = when s.isBeside (bad "only fill can look at the cells round one")
          aNumber n s = pure (Map.insert i (Kept i (sources n), s) numbers, sizes, Map.insert i Node { title = name, op = Keep n } nodes)
          aNode m op = pure (numbers, maybe sizes (\m' -> Map.insert i m' sizes) m, Map.insert i Node { title = name, op = op } nodes)
          flat = Spread { many = Nothing, isInside = False, isBeside = False }
          sum' rule js = together js >>= aNumber (Sum rule (map number js))
          colour [r, g, b, a] = Colour (number r) (number g) (number b) (number a)
          colour _ = error "a colour has four parts"
      in case (name, holds) of
        ("const", [Real v]) -> aNumber (Const (float2Double v)) flat
        ("time", []) -> aNumber Time flat
        ("knob", [Whole k]) -> let info = patch.knobs !! k in aNumber (Knob info.name info.start (info.low, info.high)) flat
        ("each", [Of g, Whole n])
          | size g == PerLight, part n `notElem` [X, Y] -> bad "a light's place has no colour"
          | otherwise -> aNumber (Each g (part n)) flat { many = Just (size g) }
        ("beside", [Of g, Whole across, Whole up, Whole n]) -> aNumber (Beside g across up (part n)) flat { many = Just (size g), isBeside = True }
        ("inside", [Whole n]) -> aNumber (Inside (part n)) flat { isInside = True }
        ("clamp", [Real low, Real high, Of a]) -> if low > high then bad "its lowest is above its highest" else sum' (Clamp (float2Double low) (float2Double high)) [a]
        ("quantise", [Whole n, Of a]) -> sum' (Quantise n) [a]
        ("pick", [Whole p, Whole n, Of a]) -> sum' (Pick (patch.palettes !! p) (part n)) [a]
        ("cells", [Whole w, Whole h]) -> aNode (Just (PerCell w h)) (Cells w h)
        ("fill", Of g : cs) -> let c = refs cs in fits (size g) c >> aNode (Just (size g)) (Fill g (colour c))
        ("diffuse", [Whole shades, Of g]) -> aNode (Just (size g)) (Diffuse (fromIntegral shades) g)
        ("draw", [Whole w, Whole h, Of s]) -> aNode (Just (PerCell w h)) (Draw w h s)
        ("before", [Whole w, Whole h, Of g]) -> aNode (Just (PerCell w h)) (Before w h g)
        ("lighten", [Of a, Of b]) | size a /= size b -> bad ("it mixes " ++ show (size a) ++ " with " ++ show (size b))
                                  | otherwise -> aNode (Just (size a)) (Lighten a b)
        ("dim", [Of k, Of g]) -> fits (size g) [k] >>= plain >> aNode (Just (size g)) (Dim (number k) g)
        ("stamp", Whole o : ns) | [x, y, r, red, green, blue, cover] <- refs ns -> do
          middle <- together [x, y, r]
          when middle.isInside (bad "only a stamp's colour can use a place inside it")
          together [x, y, r, red, green, blue, cover] >>= plain
          aNode Nothing (Stamp (if o == 0 then Brightest else OnTop) (Point (number x) (number y)) (number r) (colour [red, green, blue, cover]))
        ("place", []) -> aNode (Just PerLight) Place
        ("look", [Of x, Of y, Of s]) -> fits PerLight [x, y] >>= plain >> aNode Nothing (Look (Point (number x) (number y)) s)
        ("over", [Of a, Of b]) -> aNode Nothing (Over a b)
        (_, js) | kind == Number, Just rule <- lookup name plainRules -> sum' rule (refs js)
        _ -> error ("the table has a step that nothing reads: " ++ name)
    refs hs = [ j | Of j <- hs ]
    plainRules = [ ("plus", Plus), ("minus", Minus), ("times", Times), ("divide", Divide), ("larger", Larger)
                 , ("size", Size), ("sign", Sign), ("wave", Wave), ("root", Root) ]

-- Listing ----------------------------------------------------------------------------------

-- | A patch to read: a line for each step.
list :: Sent -> String
list p = unlines $
  [ show p.ticks ++ " ticks a second" ]
  ++ [ "knob " ++ show i ++ ": " ++ k.name ++ ", " ++ showReal k.start ++ " from " ++ showReal k.low ++ " to " ++ showReal k.high | (i, k) <- zip [0 :: Int ..] p.knobs ]
  ++ [ "palette " ++ show i ++ ": " ++ show (length c) ++ " colours" | (i, c) <- zip [0 :: Int ..] p.palettes ]
  ++ [ pad 5 (show i) ++ unwords (name : zipWith shown slots s.holds) | (i, s) <- zip [0 :: Int ..] p.steps, let (name, _, slots) = table Map.! s.code ]
  ++ [ "output " ++ show p.output ]
  where
    pad n s = s ++ replicate (n - length s) ' '
    showReal = show . double2Float
    shown slot h = case (slot, h) of
      (Part _, Whole n) -> ["x", "y", "red", "green", "blue"] !! n
      (_, Of j) -> "#" ++ show j
      (_, Real v) -> show v
      (_, Whole n) -> show n
