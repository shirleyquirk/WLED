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

Everything is a function from a spot to a value. A spot is a point of a canvas (no size, no pixels), a light's place in the
room, or `()` for one value that's the same everywhere. Blocks turn one such function into another, so they stack with `.`
and `$`. Use a name twice and it's a graph, worked out once (`haze`).

- **Bend** the spot before asking: `spin`, `shift`, and mappings such as `fromAbove`, which goes from a light's place to a
  point of a canvas.
- **Change** the value after: `palette`, `dim`, `dither`.
- **Meet:** `over`, `add`, `lighten` join two functions of the same kind of spot.
- **`kernel`** mixes nearby points. Only points have neighbours, so using it on lights is a type error.
- **`remember`** works out this tick's values from the last tick's, on any spot: `canvas 24` (trails, fire, feedback),
  `everyLight` (dithering over time), or `single` (a number that lags). `drawn 24` uses it to work out a costly picture once.

- **`onto 12`** draws a picture, which gives it cells. Two blocks work on cells and are compiled into the player:
  `diffuse 4` (fewer shades, with the error passed on) and `spots` (each cell a soft round dot). Each also has a plain
  Haskell meaning in `Reference.hs`, and `make check` compares the two. `halftone` is the Nim preview's patch of that name.
  Branch `haskell-halftone` writes spots and ordered dithering in the language itself, which is too big for the board.

Two memories with the same definition are the same memory. Without that, GHC and MicroHs made different numbers of them.
A hooked memory, or one inside another, isn't shared this way yet: right, but it may cost twice.

The board gets this as a program of 300 to 1,700 bytes, once, and then makes every frame itself. It only draws the
canvases that `remember` and `drawn` need. Everything else is worked out just where a light is.

## Limits

- `if`, `<` and pattern matching don't work on a `Signal`, as its value isn't known yet. Use `choose` and `above`.
  Getting it wrong is a type error.
- Recursion has to stop at a depth known beforehand.
- A remembered canvas can't be delayed, as only its last tick is kept. That stops the build, but the types don't catch it.
- Everything ticks with the frame, so trails are shorter at a higher frame rate. The Nim prototype has fixed ticks; this doesn't.
- What's remembered is from 0 to 1, up to four values, in 16 bits each.
- Error diffusion can't be written in the language, as each cell waits for the one before it. It has to be a block in the player.
- Knobs can't be set while a show runs, so no MIDI or OSC yet.
- No sound or touch input yet. Not run on a real board, only an emulated ESP32.

## Measured, 29 December 2026

Emulated ESP32, 812 lights. One core at 25 frames a second has about 3,800 thousand instructions a frame, if an
instruction takes 2.5 cycles, which is a guess.

| Effect | Sent to the board | Canvas memory | Thousand instructions a frame |
|---|---|---|---|
| climb | 308 bytes | none | 432 |
| ripples | 452 bytes | none | 951 |
| comets, with trails | 336 bytes | 14.9 KB | 1,054 |
| fire | 636 bytes | 9.3 KB | 1,537 |
| swell: a lagging number, dithered at every light | 832 bytes | 6.8 KB | 1,270 |
| haze: fire used twice, once blurred | 1,040 bytes | 18.6 KB | 3,163 |
| halftone: spots over dithering, turning | 616 bytes | 2.5 KB | 771 |
| tree: fire over comets over ripples | 1,652 bytes | 24.4 KB | 3,566 |

- **Ready-compiled blocks** (`board/compiled-blocks.c`): the fire canvas takes 1,091 in the player and 318 as compiled C.
  The comets canvas takes 681 and 106.
- **GHC 9.14 in Chrome:** a 49 MB download, 255 MB unpacked, 0.5 GB of page memory. Ready in 3.5 s from this machine
  (already unpacked; not over a network). Then about 1.4 s an edit, nearly all of it rebuilding `lights/` each time.
- **MicroHs 0.18.6 in Chrome:** 1.7 MB to download, gzipped. 2.4 s an edit from nothing: 0.4 s to start, 1.3 s to compile
  `lights/` and the effect, 0.8 s to finish and run it. With `lights/` already compiled (`-CR`), 1.6 s in node. The 10 to 14 s
  reported on 28 December was mostly `-C` writing that cache out again, 5 to 9 s each time. Leave it off.
  MicroHs is slow at running, not compiling: `Sketch.hs`, which draws whole pictures in Haskell, takes 17.6 s against 0.22 s.
- **Tidal 1.10.4's core** compiles unchanged with GHC 9.4, and `FromTidal.hs` makes a 740-byte show from it. In the browser it
  doesn't build yet: the ready-made bundle has no `parsec`, and can't run the C preprocessor.
- **Copilot** can keep a canvas: a stream that repeats after exactly one canvas. A blur with memory matches the plain
  sums away from the edges, where it wraps round.
- Yesterday's figures for plain C, Copilot and MicroHs are in this file at commit e41ed23.
