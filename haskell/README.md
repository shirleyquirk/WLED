# Lights in Haskell: an experiment

Effects written in real Haskell. **Nothing here is agreed, and nothing merges.** Asked for by Benjamin, 28 December 2026.

`make check` builds it, tries examples, and laws about time on random rhythms, and compares the board's player with the plain
meaning of each effect. `make style` checks the rules in [STYLE.md](STYLE.md): read those before changing anything.

| Where | What |
|---|---|
| `lights/Effects.hs` | **Start here.** Four effects |
| `lights/Pattern.hs` | Things that happen: Tidal's idea, written from scratch |
| `lights/Signal.hs` | Things that flow, envelopes, delays, and hooks from outside |
| `lights/Light.hs` | Colours and layers |
| `lights/Program.hs` | Turns an effect into a list of operations for the board |
| `lights/Encode.hs`, `lights/CSource.hs` | Write that list as bytes for the board, or as C |
| `lights/Table.hs` | A small map, so that MicroHs needs no package |
| `lights/Reference.hs` | The slow, obvious meaning, to check against |
| `test/Properties.hs` | What each pattern function means, by example, and laws about time |
| `board/main/player.c` | Checks and runs that list on the ESP32 |
| `copilot/Main.hs` | The same effects through NASA's Copilot |
| `microhs/` | How MicroHs was tried: in wasm, and on the chip itself |
| `Sketch.hs` | The first sketch, where everything is an ordinary function |

## How it works

`Signal` is a number that may depend on time and on which light is asking. Adding two makes a bigger one; it
isn't worked out until the board does it. Haskell's laziness, lists and recursion are all used up
before that. What's left has no loops or jumps, so the board can check it and know its cost before running it.

## Limits

- `if`, `<` and pattern matching don't work on a `Signal`, as its value isn't known yet. Use `choose` and `above`.
  Getting it wrong is a type error.
- Recursion has to stop at a depth known beforehand.
- `rev` and `every` need notes that end in the cycle they start in. `slow` can make longer ones and `late` can push one
  over the edge, and then the board can be badly wrong. Use those last: `late 0.25 (rev p)`, not `rev (late 0.25 p)`.
- The lowest layer has to cover everything. Below a half-clear layer, colours come out too strong.
- No noise, sound or touch input yet. No fire or trails: a light can't see its neighbours.
- `delay` on a `phase` is exact only while the speed is steady.
- Time is a 32-bit float on the board, so after a day it moves in steps of 8 ms.
- Not run on a real board, only an emulated ESP32.

## Measured, 28 December 2026

Emulated ESP32, 812 lights, thousands of instructions a frame. One core at 25 frames a second has about 3,800,
if an instruction takes 2.5 cycles, which is a guess. Counts, not times: no real board yet.

| Effect | Sent to the board | Player | Same operations as C | Through Copilot |
|---|---|---|---|---|
| climb | 300 bytes | 478 | 122 | |
| ripples | 444 bytes | 1,055 | 487 | 860 |
| fractal | 432 bytes | 859 | 150 | |
| tree, two layers and hooks | 972 bytes | 1,654 | 700 | |

- **Player:** 4 KB of code, 4.9 KB of memory. Checking and loading a program takes about 6 thousand instructions.
- **Against the reference:** player and C are both within 1 step of 255. Of 200,000 damaged programs,
  each was refused or, for the sample that was run, did no harm (address and undefined-behaviour checks on).
- **Copilot 4.8.2:** `step()` works out one light, and shared operations are written out again each time they're used. The
  C for ripples is 63 KB of source, which gcc folds back to 1 KB of code. Each extra level of recursion doubles the
  source: 3.5, 18.7 and 79 KB for 1, 3 and 5 levels. `local` cuts the last to 20 KB. Its `sinf` and `sqrtf` were
  swapped for ours (`copilot/fair.h`) to compare like with like.
- **MicroHs 0.18.6 on the chip:** `microhs/OnChip.hs`, time as a Float, takes 1,115 thousand instructions for *one*
  light. With exact fractions it runs out of its 108 KB heap. Needs small fixes to its `esp32/config.h`:
  `stdbool.h`, `WANT_IMATH 0`, and 13,500 cells, as the biggest free piece of memory is 128 KB.
- **`Sketch.hs` in wasm (node 22):** GHC 9.14 0.22 s. MicroHs about 18 s, including compiling it. Same pictures.
- **All of `lights/`:** GHC 9.14 to wasm builds in 1.5 s, giving 1.2 MB (0.5 MB gzipped). MicroHs's compiler running in wasm
  takes 10 to 14 s to compile and run it, and its output is byte for byte the same as GHC's.
- Not measured: GHC's JavaScript backend, and GHC itself running in a browser (a 49 MB download).
