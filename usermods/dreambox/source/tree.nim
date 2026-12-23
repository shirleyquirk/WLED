## A string of lights wound evenly round a cone, as on a Christmas tree: what to
## go by until the real one has been measured (survey.nim).
##
## Number the lights from the tip down and the string is a raster scan with no
## flyback: `left` and `right` are the next lights along, and `above` is one
## turn back. Only the length of a row changes, growing towards the bottom.
import std/math
import dreambox, lay

type
  Tree* = object
    lights*: int
    turns*: float                 # how many times the string goes round
    taper*: float                 # 1 = an even cone; more = slim and tight at the top
    twist*: float                 # turns from the tip of the string to the front
    width*: float                 # what the string's length says the tree must be
    shape*: Shape

func along(tree: Tree; i: int): float =
  ## How far round light `i` is, 0..1 of all the turns. Each turn is longer
  ## than the last, so the string is used up as a power of the turns.
  pow((i.float + 0.5) / tree.lights.float, 1 / (tree.taper + 1))

func initTree*(lights: int; length, turns, taper, twist: float): Tree =
  result = Tree(
    lights: lights, turns: turns, taper: taper, twist: twist,
    width: length * (taper + 1) / (PI * turns))
  let tree = result
  func light(turn: float): int =                 # which light is at this turn
    if turn < 0 or turn >= turns: Off
    else: int(lights.float * pow(turn / turns, taper + 1))
  for i in 0 ..< lights:
    let
      turn = turns * tree.along(i)
      facing = turn + twist
      quarter = int(4 * (facing - floor(facing)) + 0.5) mod 4   # 0 faces front
      storey = int(4 * turn / turns)
    result.shape.add(
      x = i, y = int(turn), zone = storey * 4 + quarter,
      left = i - 1,
      right = if i + 1 < lights: i + 1 else: Off,
      above = min(i - 1, light(turn - 1)),
      below = light(turn + 1))

func place*(tree: Tree; i: int): tuple[angle, down, radius: float] =
  ## Where a light is: angle from the front in radians, 0..1 from tip to base,
  ## and how far out from the trunk. Heights also bunch up a little at the top.
  let u = tree.along(i)
  (2 * PI * (tree.turns * u + tree.twist), pow(u, 1.25), tree.width / 2 * pow(u, tree.taper))

func spots*(tree: Tree; fromBase: bool): seq[Spot] =
  ## Where each light is, in the order they're wired: from the bottom, or the top.
  for k in 0 ..< tree.lights:
    let (angle, down, radius) = tree.place(if fromBase: tree.lights - 1 - k else: k)
    result.add Spot(on: true, turn: angle / (2 * PI), down: down, radius: radius / (tree.width / 2))
