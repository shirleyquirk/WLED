-- | Things that happen. Tidal's idea, written from scratch: a pattern answers
-- "which events touch this span?". Each one also knows how many cycles it takes
-- to come round again, which is what lets the board hold it as a short list.
module Pattern
  ( Time,
    Span (..),
    Event (..),
    Pattern (..),
    InTime (..),
    fast,
    steps,
    euclid,
    stack,
    rev,
    every,
  )
where

import Data.Ratio (numerator)

-- | 1 is one cycle. Exact fractions, so rhythms never drift.
type Time = Rational

data Span = Span {from, to :: Time}

data Event a = Event {start, stop :: Time, value :: a}
  deriving (Eq, Show)

data Pattern a = Pattern
  { -- | How many cycles until it repeats.
    cycles :: Integer,
    -- | No event lasts longer than this. It says how far away one can start and still be heard.
    longest :: Time,
    query :: Span -> [Event a]
  }

instance Functor Pattern where
  fmap f rhythm = rhythm {query = map (mapValue f) . query rhythm}
    where
      mapValue g event = event {value = g (value event)}

-- | Things that can be moved about in time: patterns, signals and lights.
-- How much slower has to be above 0.
class InTime a where
  late :: Time -> a -> a
  slow :: Time -> a -> a

fast :: (InTime a) => Time -> a -> a
fast factor = slow (1 / factor)

instance InTime (Pattern a) where
  late wait rhythm = rhythm {query = retimed (+ wait) (subtract wait) rhythm}
  slow factor rhythm =
    Pattern
      { -- The fewest whole cycles that hold a whole number of repeats.
        cycles = numerator (fromInteger (cycles rhythm) * factor),
        longest = longest rhythm * factor,
        query = retimed (* factor) (/ factor) rhythm
      }

-- | Ask the pattern in its own time, and give the answer in ours.
retimed :: (Time -> Time) -> (Time -> Time) -> Pattern a -> Span -> [Event a]
retimed toOurs toIts rhythm (Span begin end) =
  [ Event (toOurs eventStart) (toOurs eventStop) v
    | Event eventStart eventStop v <- query rhythm (Span (toIts begin) (toIts end))
  ]

-- | An event that starts exactly at the end of the span counts, so asking about a single moment
-- finds what starts there. One that stops exactly at its beginning doesn't.
touches :: Event a -> Span -> Bool
touches event (Span begin end) = start event <= end && stop event > begin

-- | The whole cycles that a span reaches into.
cyclesIn :: Span -> [Integer]
cyclesIn (Span begin end) = [floor begin .. floor end]

-- | One cycle of equal steps, repeated forever. Nothing is a rest.
steps :: [Maybe a] -> Pattern a
steps slots = Pattern 1 1 $ \window ->
  [ event
    | cycleNo <- cyclesIn window,
      (slotNo, Just v) <- zip [0 ..] slots,
      let slotStart = fromInteger cycleNo + fromInteger slotNo / count,
      let event = Event slotStart (slotStart + 1 / count) v,
      event `touches` window
  ]
  where
    count = fromIntegral (length slots)

-- | Some hits, spread as evenly as they'll go over some steps.
euclid :: Int -> Int -> Pattern Double
euclid hits count = steps [if isHit step then Just 1 else Nothing | step <- [0 .. count - 1]]
  where
    isHit step = step * hits `mod` count < hits

-- | All at once.
stack :: [Pattern a] -> Pattern a
stack layers =
  Pattern
    { cycles = foldr (lcm . cycles) 1 layers,
      longest = foldr (max . longest) 0 layers,
      query = \window -> concatMap (`query` window) layers
    }

-- | Each cycle backwards. An event belongs to the cycle it starts in, so one that runs over the
-- end of its cycle runs over the beginning once it's turned round.
rev :: Pattern a -> Pattern a
rev rhythm = rhythm {query = reversed}
  where
    reversed window =
      [ event
        | -- Turned round, an event can reach back from a later cycle.
          cycleNo <- cyclesIn window {to = to window + longest rhythm},
          event <- map (turnRound cycleNo) (startingIn cycleNo rhythm),
          event `touches` window
      ]
    turnRound cycleNo event =
      event {start = mirror cycleNo (stop event), stop = mirror cycleNo (start event)}
    -- The start of the cycle becomes its end, and the other way about.
    mirror cycleNo t = 2 * fromInteger cycleNo + 1 - t

-- | Change the last of every so many cycles. An event belongs to the cycle it starts in.
--
-- The count has to be 1 or more, or the program stops with "divide by zero".
every :: Integer -> (Pattern a -> Pattern a) -> Pattern a -> Pattern a
every count change usual =
  Pattern
    { cycles = count * lcm (cycles usual) (cycles changed),
      longest = longestEither,
      query = \window ->
        [ event
          | -- One that began in an earlier cycle can still be going.
            cycleNo <- cyclesIn window {from = from window - longestEither},
            event <- startingIn cycleNo (if isLast cycleNo then changed else usual),
            event `touches` window
        ]
    }
  where
    changed = change usual
    longestEither = max (longest usual) (longest changed)
    isLast cycleNo = cycleNo `mod` count == count - 1

-- | The events that start in one cycle.
startingIn :: Integer -> Pattern a -> [Event a]
startingIn cycleNo rhythm = [event | event <- query rhythm wholeCycle, floor (start event) == cycleNo]
  where
    wholeCycle = Span (fromInteger cycleNo) (fromInteger cycleNo + 1)
