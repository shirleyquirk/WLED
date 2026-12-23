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

type Mapping* = object
  ## How a picture is laid on the tree.
  above*: bool                    # laid over it like a disc, or wrapped round it
  zoom*: float                    # 2 = the picture twice as big
  right*, down*: float            # shift, in pictures
  open*: float                    # from above: 0 = as seen, 1 = the middle spread out
  spun*: float                    # turns the picture has been rotated

func fold(v: float): float =
  ## Past an edge the picture carries on as its own reflection.
  let t = abs(v) - 2 * floor(abs(v) / 2)
  if t > 1: 2 - t else: t

func sample(pic: Picture; u, v: float): float =
  ## Brightness at 0..1 across and down, blended from the nearest four.
  let
    x = fold(u) * (pic.w - 1).float
    y = fold(v) * (pic.h - 1).float
    (x0, y0) = (int(x), int(y))
    (x1, y1) = (min(pic.w - 1, x0 + 1), min(pic.h - 1, y0 + 1))
    (fx, fy) = (x - x0.float, y - y0.float)
  (pic[x0, y0] * (1 - fx) + pic[x1, y0] * fx) * (1 - fy) +
    (pic[x0, y1] * (1 - fx) + pic[x1, y1] * fx) * fy

func cover*(tree: Tree; pic: Picture; m: Mapping; dst: var Light) =
  ## From above, the tip is the middle of the picture and the front of the tree
  ## is its bottom edge. Wrapped, the picture appears once on the front and
  ## mirrored on the back, so there is no seam.
  for i in 0 ..< tree.lights:
    let
      (facing, down, _) = tree.place(i)
      angle = facing + 2 * PI * m.spun
    if m.above:
      let
        far = pow(tree.along(i), tree.taper * (1 - m.open) + 0.5 * m.open) / 2 / m.zoom
        side = min(pic.w, pic.h).float               # keep circles round
        x = far * sin(angle) * side / pic.w.float
        y = far * cos(angle) * side / pic.h.float
      dst[i] = pic.sample(0.5 + x - m.right, 0.5 + y - m.down)
    else:
      let x = 0.5 + arcsin(sin(angle)) / PI / m.zoom - m.right
      # Turns are far apart, so each light stands for the height around it.
      var sum = 0.0
      for step in -2 .. 2:
        let y = clamp(down + step.float / 5 / tree.turns, 0.0, 1.0)
        sum += pic.sample(x, 0.5 + (y - 0.5) / m.zoom - m.down)
      dst[i] = sum / 5
