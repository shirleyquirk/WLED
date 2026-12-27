## Patches to start from. Palettes: 0 sea, 1 embers, 2 party, 3 warm white.
import hooks, patch
const patchNames* = ["Halftone", "Reef", "Hearth", "Whirl", "Snow globe", "Your video", "Stack"]
func ready*(which: int): Patch =
  result.cells = 30
  result.movers.lfos = [Lfo(shape: Sine, rate: 5), Lfo(shape: Ramp, rate: 2)]
  template h(i: int, k: Knobs): untyped = result.layers[i].hooks[k]
  template s(i, j, k: int): untyped = result.layers[i].stages[j].hooks[k]
  case which
  of 0:                                          # a few big dots, as wide as they're bright
    result.layers = @[layer(sAurora, 2, stages = [stage(Resize, 12), stage(Crush, 4), stage(Spots, 0.9, 0.3, 1)])]
    s(0, 2, 0) = hook(0.3, 2.5, 0.9, by = Lfo1, depth = 0.3)
    h(0, kTurn).by = Lfo2; h(0, kTurn).depth = 1
  of 1:                                          # ripples bend the sea, and light it
    result.layers = @[
      layer(sAurora, 0, stages = [stage(Spots)]),
      layer(sRipples, 0, Lighten, [stage(Trail, 0.85), stage(Spots)]),
      layer(sSea, 0, Add, [stage(Spots, 1.4)])]
    result.layers[0].solid = true
    h(0, kTurn).by = Lfo2; h(0, kTurn).depth = 1
    h(1, kTone).at = 0.4
    h(2, kBend).at = 0.35; h(2, kAmount).at = 0.6
  of 2:                                          # fire, with sparks, breathing
    result.layers = @[
      layer(sFire, 1, stages = [stage(Spots)]),
      layer(sTwinkle, 1, Add, [stage(Trail, 0.8), stage(Spots)])]
    h(0, kOne).at = 0.7; h(0, kTwo).at = 0.2
    s(0, 0, 0) = hook(0.3, 2.5, 1.5, by = Lfo1, depth = 0.3)
    h(1, kTone).at = 0.4; h(1, kOne).at = 0.12; h(1, kTwo).at = 0
  of 3:                                          # feeding back on itself
    result.layers = @[
      layer(sComet, 2, stages = [stage(Trail, 0.96, 1.03, 0.02), stage(Spots, 1.4)]),
      layer(sSea, 3, Multiply, [stage(Spots)])]
    h(0, kSpeed).at = 2; h(0, kTurn).by = Lfo2; h(0, kTurn).depth = 1
    h(1, kAmount) = hook(0, 1, 0.5, by = Lfo1, depth = 0.6)
  of 4:                                          # warm lights, seen only where the noise lets them through
    result.layers = @[
      layer(sTwinkle, 3, stages = [stage(Spots, 0.8)]),
      layer(sAurora, 3, Cut, [stage(Spots)]),
      layer(sComet, 0, Add, [stage(Trail, 0.9), stage(Spots)])]
    h(0, kOne).at = 1; h(0, kTwo).at = 0.8
    h(1, kTwo).at = 1; h(1, kSpeed).at = 0.7
    h(2, kSpeed).at = 0.4; h(2, kAmount).at = 0.5
  of 5:
    result.layers = @[layer(Frames, stages = [stage(Resize, 14), stage(Crush, 5), stage(Spots, 1.1, 0.8, 0.5)])]
  else:                                          # six cheap layers, straight on the lights
    result.layers = @[layer(sSea, 0), layer(sAurora, 0, Multiply), layer(sRipples, 2, Lighten),
      layer(sTwinkle, 3, Add), layer(sComet, 2, Add), layer(sComet, 1, Add)]
    for l in result.layers.mitems: l.straight = true
    h(4, kSpeed).at = 0.7; h(5, kSpeed).at = 1.3
