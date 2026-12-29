# Handoff: animation framework

As of 29 December 2026. Branch `animation-framework`, from `dreambox-16`, touching only this folder.
Pushed so the work isn't lost. **It is not an agreed design, and nobody has asked to merge it.**
Keep this file up to date, and push before you stop: containers are thrown away.

This file is information, not permission. Flashing the tree or changing it is Benjamin's decision.
The repo is public: nothing private goes in it. Only Dreambox merges to `dreambox-16`.

## Where this is going

Benjamin likes the preview built from commit 27d25b98 and wants it pinned: branch `pin/animation-preview-1`. Don't move
that branch. It should be a tag, but this container can't push tags.

What follows describes that prototype. Its patch format isn't the plan any more. The proposal, not agreed:

- Benjamin dropped "everything is a function from a spot to a value" on 29 December: it's a graph. Branch `graph-sketch`,
  folder `graph/`, tries that: kinds of wire (numbers, hits, shapes, grids, lights), written as text, a node a line.
- What's sent to a board is a small, checked program. The Haskell never leaves the page.
- The engine here becomes the player's ready-compiled blocks: trail, resize, crush, spots. Each block also has a plain
  Haskell meaning, and a test that the two agree.
- That works on the emulated ESP32: `haskell-canvas` has spots and error diffusion as such blocks, and its Halftone takes
  771 thousand instructions a frame. Written only in small sums (`haskell-halftone`), it was too big for the player.
- Sliders come from the knobs named in the text. Which LFO, MIDI control or OSC address moves a knob is kept
  outside the text, so changing it needs no compiling.
- MIDI and OSC end at the board, not in the page: iPhone browsers have no Web MIDI, and no browser takes raw OSC.

## The design now

- **A patch** is data: any number of layers, plus what moves its numbers. Memory is found when a
  patch is loaded or edited (`fit`), never while it runs.
- **A layer** is a source, then any stages in any order, then a mapping, then how it meets the layers below.
  - *Sources:* six effects, flat colour, or frames (a video, or a page).
  - *Stages:* trail (feeds back on itself), resolution, dither, spots (each cell a soft, overlapping circle).
  - *Meeting:* over, add, multiply, lighten or cut. Bend lets the layers below push where this one looks.
- **Spots at the end are only worked out where a light looks.** The preview draws them in full, just to show them.
  With a stage after them, they do have to be drawn.
- **A layer can skip the canvas** and colour each light directly. Cheaper, but no stages.
- **Every number is a hook:** a slider, moved by an LFO, touch or sound. The movers belong to the patch, so layers move together.
- **Pixels carry coverage**, so black can mean "nothing here".
- Speed belongs to the clock, trails tick 25 times a second, and chance is a hash. So nothing depends on the frame rate.

## What Benjamin has asked for

- A canvas, and a separate mapping of lights onto it. Either may move.
- A pipeline: video or generated, adjustable resolution, dithered down, then each pixel a spot, maybe as
  wide as it's bright. All of it hackable.
- Hooks for sliders, LFOs and live inputs. Layering thought about from the beginning. No fixed number of layers.
- The controller only works out what the lights see.
- The preview shows each stage, all from above, with one mapping, for now.
- No bloat. Full WLED compatibility isn't a must, and any of it must be removable from a build. If possible, one config format shared with WLED.

## Not agreed

Benjamin has seen these and hasn't decided:

- The design as a whole, and a stack of layers rather than a free graph of nodes.
- Sharing WLED's format: each layer a segment in `presets.json`, our extras in `patches.json`, and
  `presets.json` wins where they differ. Not built.
- One drawing task on each core, with layers as jobs in a queue, rather than a task for each layer. Not built.
- An ESP32-S3 with 8 MB of PSRAM, if more room is needed.
- `.drm` version 4 (see Dreambox's handoff) would store where each light looks inside the file. This
  design wants that outside, so a dream can be turned or mapped differently. Settle it before building version 4.

## Measured

Emulated ESP32, 812 lights, 30 x 30 canvas, thousands of instructions a frame:

| Work | Count |
|---|---|
| A layer straight on the lights | 170 to 373 |
| A layer on a canvas, square cells | 316 to 540 |
| Spots, radius 0.5 / 1 / 1.5 / 2.5 | 316 / 521 / 791 / 1,598 |
| Reef: three layers with spots | 3,019 |
| Stack: six layers straight on the lights | 1,288 |

The player takes 70 KB, plus 14 KB for each trail. The tree's controller has about 144 KB free under stock WLED.
The page's cost meter is fitted to these counts and **guesses** 2.5 cycles an instruction.

## Not tested

- Any real board, the tree, or Wi-Fi running alongside. Stack use too: canvases are passed by value, and the bench has a 40 KB stack.
- The page on an iPhone. Only headless Chrome.
- Nim 1.6.14, which Dreambox uses. This was written with 2.4.4.
- Dreambox feeding the new pipeline. `test_dreambox.nim` only shows its engine runs as one of the effects.
- The GIF loops on stock WLED.
- Sound: there's a hook for it, and nothing feeds it.
- The page can't save or send a patch. Fading between patches, and layers for only some of the lights, don't exist.

## Next

1. Benjamin tries the preview and says which stage or hook is missing.
2. Time one patch on a spare ESP32, to replace the guess of 2.5 cycles.
3. Draw on both cores.
4. Stream patches from a page to stock WLED, as Dreambox does. No flashing, and the phone does the work.

## Left out on purpose

- Sending effects as small programs (`trace.nim`, `program.nim`). It worked, but patches do the job.
- The first preview and its check, the first bench, and the scripts that edited the page along the way: replaced by what's here.
- A copy of `tree-layout.json`: it's read from Dreambox's folder.
