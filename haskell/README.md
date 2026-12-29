# Lights in Haskell: an experiment

Effects written in real Haskell. **Nothing here is agreed, and nothing merges.** Asked for by Benjamin, 28 December 2026.
This branch, `haskell-canvas`, adds canvases. It starts from `haskell-lights` at e41ed23, before the style rules and review
fixes there, and has not been merged with them. The code here is not in that style yet.

`make check` builds it and compares the board's player with the plain meaning of each effect.

| Where | What |
|---|---|
| `lights/Effects.hs` | **Start here.** Ripples, comets with trails, fire, and all of them layered |
| `lights/Chained.hs` | The same thing written with dots, dollars and ampersands |
| `lights/Light.hs` | Colours, canvases, layers, mappings, and `remember`, which gives trails and neighbours |
| `lights/Pattern.hs` | Things that happen: Tidal's idea, written from scratch |
| `lights/Signal.hs` | Things that flow, envelopes, delays, and hooks from outside |
| `lights/Program.hs` | Turns an effect into a short program for the board |
| `lights/Reference.hs` | The slow, obvious meaning, to check against |
| `board/main/player.c` | Checks that program and runs it on the ESP32 |
| `tidal/FromTidal.hs` | Rhythms from Tidal's own library. GPL-3.0, so kept apart, and not part of the build |
| `browser/` | GHC itself in a page, compiling effects |
| `copilot/` | The same ideas through NASA's Copilot; `canvas/` is a blur with memory |
| `mistakes/run.sh`, `nim/` | Which mistakes the compiler catches, and a sketch of the same language in Nim |
| `microhs/` | How MicroHs was tried: in wasm, and on the chip itself |
| `Sketch.hs` | The first sketch, where everything is an ordinary function |

## The shape of it

1. A **picture** is a colour for every point of a canvas. It has no size and no pixels.
2. `remember` keeps a canvas from one tick to the next, and works out the next one from the last. Trails, blur, fire
   and feedback are all that one idea.
3. A **mapping**, such as `fromAbove`, turns a picture into a **layer**: a colour for every place in the room.
4. **Layers** meet with `over`, `add` or `lighten`. Pictures can too, before they're mapped.

The board gets this as a program of 300 to 1,600 bytes, once, and then makes every frame itself. It only draws the
canvases that `remember` needs. Everything else is worked out just where a light is.

## Limits

- `if`, `<` and pattern matching don't work on a `Signal`, as its value isn't known yet. Use `choose` and `above`.
  Getting it wrong is a type error.
- Recursion has to stop at a depth known beforehand.
- A remembered canvas can't be delayed, as only its last tick is kept. That stops the build, but the types don't catch it.
- Everything ticks with the frame, so trails are shorter at a higher frame rate. The Nim prototype has fixed ticks; this doesn't.
- No sound or touch input yet. Not run on a real board, only an emulated ESP32.

## Measured, 29 December 2026

Emulated ESP32, 812 lights. One core at 25 frames a second has about 3,800 thousand instructions a frame, if an
instruction takes 2.5 cycles, which is a guess.

| Effect | Sent to the board | Canvas memory | Thousand instructions a frame |
|---|---|---|---|
| climb | 308 bytes | none | 432 |
| ripples | 452 bytes | none | 944 |
| comets, with trails | 336 bytes | 14.9 KB | 1,050 |
| fire | 588 bytes | 9.3 KB | 1,468 |
| tree: fire over comets over ripples | 1,604 bytes | 24.4 KB | 3,485 |

- **Ready-compiled blocks** (`board/compiled-blocks.c`): the fire canvas takes 1,091 in the player and 318 as compiled C.
  The comets canvas takes 681 and 106.
- **GHC 9.14 in Chrome:** a 49 MB download, 255 MB unpacked, 0.5 GB of page memory. Ready in 3.5 s from this machine
  (already unpacked; not over a network). Then about 1.4 s an edit, nearly all of it rebuilding `lights/` each time.
- **Tidal 1.10.4's core** compiles unchanged with GHC 9.4, and `FromTidal.hs` makes a 740-byte show from it. In the browser it
  doesn't build yet: the ready-made bundle has no `parsec`, and can't run the C preprocessor.
- **Copilot** can keep a canvas: a stream that repeats after exactly one canvas. A blur with memory matches the plain
  sums away from the edges, where it wraps round.
- Yesterday's figures for plain C, Copilot and MicroHs are in this file at commit e41ed23.
