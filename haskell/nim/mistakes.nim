import lights
let dotP: Picture = dot
let fireP: Picture = fire
template attempt(what: string, body: untyped) =
  echo (when compiles((let mine {.inject.}: Layer = body)): "MISSED  " else: "caught  "), what

attempt "none, this one is right": dotP.spin(time / 2).trail(0.9).fromAbove.over(fireP.fromSide)
attempt "a picture never mapped to lights": dotP.spin(time).trail(0.9)
attempt "mapped twice": fireP.fromSide.fromAbove
attempt "colour where a number goes": dotP.trail(rgb(1, 0, 0)).fromAbove
attempt "forgot an argument": dotP.trail.fromAbove
attempt "wrong order of arguments": trail(0.9, dotP).fromAbove
attempt "compare on a value only the board knows": (func (at: Point): Light = (if at.u > 0: rgb(1, 0, 0) else: rgb(0, 0, 1))).fromAbove
attempt "a rhythm used as a number": (func (at: Point): Light = grey(euclid(3, 8))).fromAbove
attempt "misspelt knob": fireP.fromAbove.hook(sped, proc (s: Signal): Signal = s)
attempt "trail of 9 instead of 0.9": dotP.trail(9).fromAbove
attempt "red and blue swapped": (func (at: Point): Light = rgb(at.v, 0, at.u)).fromAbove
