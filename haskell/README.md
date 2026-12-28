# Lights in Haskell: an experiment

Effects written in real Haskell. **Nothing here is agreed, and nothing merges.** Asked for by Benjamin, 28 December 2026.

`make check` builds it and compares the board's player with the plain meaning of each effect.

| Where | What |
|---|---|
| `lights/Effects.hs` | **Start here.** Four effects |
| `lights/Pattern.hs` | Things that happen: Tidal's idea, written from scratch |
| `lights/Signal.hs` | Things that flow, envelopes, delays, and hooks from outside |
| `lights/Light.hs` | Colours and layers |
| `lights/Program.hs` | Turns an effect into a list of sums for the board, or into C |
| `lights/Reference.hs` | The slow, obvious meaning, to check against |
| `board/main/player.c` | Checks and runs that list on the ESP32 |
| `copilot/Main.hs` | The same effects through NASA's Copilot |
| `Sketch.hs` | The first sketch, where everything is an ordinary function |

## How it works

`Signal` is a number that may depend on time and on which light is asking. Adding two makes a bigger sum; it
isn't worked out until the board does it. Haskell's laziness, lists and recursion are all used up
before that. What's left has no loops or jumps, so the board can check it and know its cost before running it.

## Limits

- `if`, `<` and pattern matching don't work on a `Signal`, as its value isn't known yet. Use `choose` and `above`.
  Getting it wrong is a type error.
- Recursion has to stop at a depth known beforehand.
- No noise, sound or touch input yet. No fire or trails: a light can't see its neighbours.
- `delay` on a `phase` is exact only while the speed is steady.
- Time is a 32-bit float on the board, so after a day it moves in steps of 8 ms.
- Not run on a real board, only an emulated ESP32.
