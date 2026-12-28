-- A rhythm played on lights. Tidal's idea (a pattern answers "which events
-- touch this span?") with a sound-style ADSR envelope to turn it into light.
import Data.List (intercalate)

type Time     = Rational                      -- 1 = one cycle
data Span     = Span Time Time
data Event a  = Event { start, stop :: Time, value :: a }

type Pattern a = Span -> [Event a]            -- things that happen
type Signal a  = Time -> a                    -- things that flow
type Light     = Double -> Signal Double      -- height 0..1, then time

-- Patterns -----------------------------------------------------------------

steps :: [Maybe a] -> Pattern a               -- one cycle, repeated forever
steps xs (Span a b) =
  [ Event s e v
  | c <- [floor a .. floor b :: Integer]
  , (i, Just v) <- zip [0 ..] xs
  , let s = fromInteger c + i / n
        e = s + 1 / n
  , s <= b, e > a ]
  where n = fromIntegral (length xs)

euclid :: Int -> Int -> Pattern Double        -- k hits spread over n steps
euclid k n = steps [ if i * k `mod` n < k then Just 1 else Nothing | i <- [0 .. n - 1] ]

late :: Time -> Pattern a -> Pattern a
late d p (Span a b) = [ Event (s + d) (e + d) v | Event s e v <- p (Span (a - d) (b - d)) ]

-- Envelope -----------------------------------------------------------------

data Env = Env { attack, decay, sustain, release :: Double }

level :: Env -> Double -> Double -> Double    -- how long held, time since start
level env held t
  | t < 0     = 0
  | t < held  = on t
  | otherwise = on held * max 0 (1 - (t - held) / release env)
  where on x | x < attack env = x / attack env
             | otherwise      = max (sustain env)
                                    (1 - (1 - sustain env) * (x - attack env) / decay env)

play :: Env -> Pattern Double -> Signal Double
play env p t = maximum (0 : [ v * level env (num (e - s)) (num (t - s)) | Event s e v <- p recent ])
  where recent = Span (t - toRational (release env)) t   -- includes notes let go but still ringing

num :: Time -> Double
num = fromRational

-- A light ------------------------------------------------------------------

climb :: Env -> Pattern Double -> Light
climb env p height = play env (late (toRational height) p)

pluck, ring :: Env
pluck = Env { attack = 0.01, decay = 0.1, sustain = 0.2, release = 0.02 }
ring  = Env { attack = 0.03, decay = 0.1, sustain = 0.6, release = 0.5  }

-- Draw it: time runs left to right (2 cycles), height runs bottom to top.
main :: IO ()
main = mapM_ draw [("pluck", pluck), ("ring", ring)]
  where
    draw (name, env) = writeFile (name ++ ".pgm") $ "P2 256 32 255\n" ++ unlines
      [ intercalate " " [ show (round (255 * climb env (euclid 3 8) (fromIntegral y / 32) (fromIntegral x / 128)) :: Int)
                        | x <- [0 .. 255 :: Int] ]
      | y <- [31, 30 .. 0 :: Int] ]
