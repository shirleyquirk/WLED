-- | Sketch.hs with time as a Float, to measure MicroHs on the chip itself.
module Main (main) where

-- | 1 is one cycle.
type Time = Float

data Span = Span Time Time

data Event a = Event Time Time a

-- | Things that happen: which events touch this span?
type Pattern a = Span -> [Event a]

-- | Things that flow.
type Signal a = Time -> a

-- | From a height, 0 to 1, to its brightness over time.
type Light = Float -> Signal Float

-- Patterns -----------------------------------------------------------------

-- | One cycle of equal steps, repeated forever. Nothing is a rest.
steps :: [Maybe a] -> Pattern a
steps slots (Span begin end) =
  [ Event start stop value
    | cycleNo <- [floor begin .. floor end :: Integer],
      (slotNo, Just value) <- zip [0 ..] slots,
      let start = fromInteger cycleNo + slotNo / count,
      let stop = start + 1 / count,
      start <= end,
      stop > begin
  ]
  where
    count = fromIntegral (length slots)

-- | Some hits, spread as evenly as they'll go over some steps.
euclid :: Int -> Int -> Pattern Float
euclid hits count = steps [if isHit step then Just 1 else Nothing | step <- [0 .. count - 1]]
  where
    isHit step = step * hits `mod` count < hits

late :: Time -> Pattern a -> Pattern a
late wait rhythm (Span begin end) =
  [Event (start + wait) (stop + wait) value | Event start stop value <- rhythm (Span (begin - wait) (end - wait))]

-- Envelope -----------------------------------------------------------------

-- | How a note swells and fades. `sustain` is a brightness; the others are times.
data Env = Env {attack, decay, sustain, release :: Float}

-- | How far a note has swelled, from how long it's held and how long ago it began.
level :: Env -> Float -> Float -> Float
level env held age
  | age < 0 = 0
  | age < held = whileHeld age
  | otherwise = whileHeld held * max 0 (1 - (age - held) / release env)
  where
    whileHeld since
      | since < attack env = since / attack env
      | otherwise = max (sustain env) (1 - (1 - sustain env) * (since - attack env) / decay env)

-- | A rhythm as brightness. Where notes overlap, the brightest wins.
play :: Env -> Pattern Float -> Signal Float
play env rhythm now = maximum (0 : map brightness (rhythm recent))
  where
    -- Notes that were let go may still be ringing.
    recent = Span (now - release env) now
    brightness (Event start stop value) = value * level env (stop - start) (now - start)

-- A light ------------------------------------------------------------------

-- | Each height hears the rhythm a little later.
climb :: Env -> Pattern Float -> Light
climb env rhythm height = play env (late height rhythm)

ring :: Env
ring = Env {attack = 0.03, decay = 0.1, sustain = 0.6, release = 0.5}

foreign import ccall "report" report :: Int -> IO ()

-- | Ten heights at four moments, one at a time so that onchip.c can count what each costs.
main :: IO ()
main = mapM_ report [shade y column | column <- [100 .. 103], y <- [0 .. 9]]
  where
    shade :: Int -> Int -> Int
    shade y column = round (255 * climb ring (euclid 3 8) (fromIntegral y / 32) (fromIntegral column / 128))
