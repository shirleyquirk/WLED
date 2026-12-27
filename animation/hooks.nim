## Every number in a patch is a hook: a slider, and maybe something moving it.
## What moves them belongs to the patch, so several hooks can move together.
import core
type
  Shape* = enum Sine, Ramp, Wander
  Lfo* = object
    shape*: Shape
    rate*: float32                               ## times a minute
    phase: float32
    laps: int32
  Mover* = enum None, Lfo1, Lfo2, TouchX, TouchY, Sound
  Movers* = object
    lfos*: array[Lfo1 .. Lfo2, Lfo]
    inputs*: array[TouchX .. Sound, float32]     ## 0..1, from wherever they come
    push: array[Mover, float32]                  ## what each is doing now, -0.5..0.5
  Hook* = object
    lo*, hi*, at*: float32                       ## the slider
    by*: Mover
    depth*: float32                              ## how much of the range it's moved over; may be negative
    round*: bool                                 ## the top of the range is the bottom again

func hook*(lo, hi, at: float32; round = false; by = None; depth = 0.5'f32): Hook =
  Hook(lo: lo, hi: hi, at: at, round: round, by: by, depth: depth)

func move*(m: var Movers; seconds: float32) =
  ## The phase adds up, so a change of rate never makes it jump.
  for i, l in m.lfos.mpairs:
    l.phase += seconds * l.rate * (1 / 60'f32)
    let whole = floor(l.phase)
    l.phase -= whole
    l.laps = (l.laps + int32(whole)) and 0xffff
    m.push[i] = case l.shape
      of Sine: wave(l.phase) * 0.5'f32
      of Ramp: l.phase - 0.5'f32
      of Wander: noise(float32(l.laps) + l.phase, float32(ord(i)), 0.5) - 0.5'f32
  for i in TouchX .. Sound:
    m.push[i] += (m.inputs[i] - 0.5'f32 - m.push[i]) * least(1, seconds * 12)

func now*(h: Hook; m: Movers): float32 =
  let v = h.at + m.push[h.by] * h.depth * (h.hi - h.lo)
  if h.round: h.lo + fract((v - h.lo) / (h.hi - h.lo)) * (h.hi - h.lo)
  else: least(most(v, h.lo), h.hi)
