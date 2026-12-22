## A string of lights wound round a cone, as on a Christmas tree.
##
## Number the lights from the tip down and the string is a raster scan with no
## flyback: `left` and `right` are the next lights along, and `above` is one
## turn back. Only the length of a row changes, growing towards the bottom.
import std/math
import dreambox, dither, scenes

type
  Tree* = object
    lights*: int
    turns*: float                 # how many times the string goes round
    shape*: Shape

func initTree*(lights: int; length, width, height: float): Tree =
  ## `length` of string, evenly wound. All lengths in the same unit.
  let
    slant = hypot(height, width / 2)
    pitch = PI * width / 2 * slant / length      # between turns, down the slope
    turns = slant / pitch
    n = lights.float
  result = Tree(lights: lights, turns: turns)
  for i in 0 ..< lights:
    # The string covers area evenly, so distance from the tip goes as a root.
    let
      turn = turns * sqrt((i.float + 0.5) / n)
      quarter = int(4 * (turn - floor(turn)) + 0.5) mod 4   # 0 faces front
      storey = int(4 * turn / turns)
    func light(turn: float): int =               # which light is at this turn
      if turn < 0 or turn >= turns: Off else: int(n * (turn / turns) ^ 2)
    result.shape.add(
      x = i, y = int(turn), zone = storey * 4 + quarter,
      left = i - 1,
      right = if i + 1 < lights: i + 1 else: Off,
      above = min(i - 1, light(turn - 1)),
      below = light(turn + 1))

func place*(tree: Tree; i: int): tuple[angle, down: float] =
  ## Where a light is: angle from the front in radians, and 0..1 tip to base.
  let down = sqrt((i.float + 0.5) / tree.lights.float)
  (2 * PI * tree.turns * down, down)

func wrap*(tree: Tree; pic: Picture; dst: var Light) =
  ## Put a picture on the tree, once on the front and mirrored on the back, so
  ## there is no seam. Each light averages the height its turn stands for.
  let reach = int(pic.h.float / tree.turns / 2)
  for i in 0 ..< tree.lights:
    let
      (angle, down) = tree.place(i)
      x = int((0.5 + arcsin(sin(angle)) / PI) * (pic.w.float - 0.001))
      y = int(down * pic.h.float)
    var sum, n = 0.0
    for row in max(0, y - reach) .. min(pic.h - 1, y + reach):
      sum += pic[x, row]
      n += 1
    dst[i] = sum / n
