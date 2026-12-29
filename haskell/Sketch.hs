-- | A rhythm played on lights. Tidal's idea (a pattern answers "which events
-- touch this span?") with a sound-style ADSR envelope to turn it into light.
module Main (main) where

-- | 1 is one cycle.
type Time = Rational

data Span = Span Time Time

data Event a = Event Time Time a

-- | Things that happen: which events touch this span?
type Pattern a = Span -> [Event a]

-- | Things that flow.
type Signal a = Time -> a

-- | From a height, 0 to 1, to its brightness over time.
type Light = Double -> Signal Double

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
euclid :: Int -> Int -> Pattern Double
euclid hits count = steps [if isHit step then Just 1 else Nothing | step <- [0 .. count - 1]]
  where
    isHit step = step * hits `mod` count < hits

late :: Time -> Pattern a -> Pattern a
late wait rhythm (Span begin end) =
  [Event (start + wait) (stop + wait) value | Event start stop value <- rhythm (Span (begin - wait) (end - wait))]

-- Envelope -----------------------------------------------------------------

-- | How a note swells and fades. `sustain` is a brightness; the others are times.
data Env = Env {attack, decay, sustain, release :: Double}

-- | How far a note has swelled, from how long it's held and how long ago it began.
level :: Env -> Double -> Double -> Double
level env held age
  | age < 0 = 0
  | age < held = whileHeld age
  | otherwise = whileHeld held * max 0 (1 - (age - held) / release env)
  where
    whileHeld since
      | since < attack env = since / attack env
      | otherwise = max (sustain env) (1 - (1 - sustain env) * (since - attack env) / decay env)

-- | A rhythm as brightness. Where notes overlap, the brightest wins.
play :: Env -> Pattern Double -> Signal Double
play env rhythm now = maximum (0 : map brightness (rhythm recent))
  where
    -- Notes that were let go may still be ringing.
    recent = Span (now - toRational (release env)) now
    brightness (Event start stop value) = value * level env (fromRational (stop - start)) (fromRational (now - start))

-- A light ------------------------------------------------------------------

-- | Each height hears the rhythm a little later.
climb :: Env -> Pattern Double -> Light
climb env rhythm height = play env (late (toRational height) rhythm)

pluck, ring :: Env
pluck = Env {attack = 0.01, decay = 0.1, sustain = 0.2, release = 0.02}
ring = Env {attack = 0.03, decay = 0.1, sustain = 0.6, release = 0.5}

-- | Draw it: time runs left to right (2 cycles), height runs bottom to top.
main :: IO ()
main = mapM_ draw [("pluck", pluck), ("ring", ring)]
  where
    draw (name, env) = writeFile (name ++ ".pgm") ("P2 256 32 255\n" ++ unlines (map (row env) [31, 30 .. 0]))
    row :: Env -> Int -> String
    row env y = unwords [show (shade env y column) | column <- [0 .. 255]]
    shade :: Env -> Int -> Int -> Int
    shade env y column = round (255 * climb env (euclid 3 8) (fromIntegral y / 32) (fromIntegral column / 128))
