-- | Colours, and how layers meet.
module Light (Light (..), rgb, glow, palette, over, add) where

import Pattern (InTime (..))
import Signal

-- | `cover` is how much it hides what's below: 0 nothing, 1 everything.
data Light = Light {red, green, blue, cover :: Signal}

instance Changes Light where
  signalsIn light = [red light, green light, blue light, cover light]
  changeEach change light =
    Light
      { red = change (red light),
        green = change (green light),
        blue = change (blue light),
        cover = change (cover light)
      }

instance InTime Light where
  late = lateBy
  slow = slowBy

rgb :: Signal -> Signal -> Signal -> Light
rgb r g b = Light {red = r, green = g, blue = b, cover = 1}

-- | Where the glow is dark, what's below shows.
glow :: Light -> Signal -> Light
glow light amount = light {cover = cover light * amount}

-- | Evenly spaced colours, from 0 to 1.
palette :: [Light] -> Signal -> Light
palette colours position =
  Light {red = mix red, green = mix green, blue = mix blue, cover = mix cover}
  where
    lastColour = fromIntegral (length colours - 1)
    scaled = clamp 0 lastColour (position * lastColour)
    -- Each colour is full at its own place, and gone by the time we reach its neighbours.
    mix channel = sum [channel colour * nearness colourNo | (colourNo, colour) <- zip [0 ..] colours]
    nearness colourNo = higher 0 (1 - abs (scaled - fromInteger colourNo))

-- | Top first. The lowest layer has to cover everything: if it doesn't, its colours still show
-- at full strength.
over, add :: Light -> Light -> Light
over top below =
  Light
    { red = covering red,
      green = covering green,
      blue = covering blue,
      cover = cover top + cover below * (1 - cover top)
    }
  where
    covering channel = choose (cover top) (channel top) (channel below)
add top below =
  Light {red = total red, green = total green, blue = total blue, cover = 1}
  where
    total channel = channel top * cover top + channel below * cover below

infixr 5 `over`, `add`
