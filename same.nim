## Does every target dream the same dream? Compare the output of
##   nim c -r same.nim    and    nim js -d:nodejs -r same.nim
import dreambox, dither, player, seed, tree

var d = initDice(1234)

proc check(name: string; shape: Shape; across: int; how: Dither) =
  let box = newBox(shape, 5)
  var
    a, b, c = newSeq[uint8](shape.len)
    light = newSeq[float](shape.len)
    debt: Debt
    hash = 7
  a.noise(d, 5)
  for t in 0 ..< 200:                            # a drifting blob, no sin or exp
    for i in 0 ..< shape.len:
      let (u, v) = ((i mod across + t) mod across - across div 2, i div across - 15)
      light[i] = 40 / float(40 + u * u + v * v)
    light.dither(b, 5, how, shape, debt, d)
    box.learn(a, b)
    swap(a, b)
  for _ in 0 ..< 200:
    box.dream(a, b, c, 0.01, d)
    swap(a, b)
    for v in a: hash = (hash * 31 + v.int) mod 1_000_003
  echo name, " ", how, " ", hash
  let file = box.squeeze(20_000).pack(shape, default(array[MaxLevels, array[3, uint8]]), false, 20)
  var player = Player(dice: d)
  doAssert player.open(file)
  hash = file.len
  for v in file: hash = (hash * 31 + v.int) mod 1_000_003
  for _ in 0 ..< 100:
    player.dream(file, a, b, c, 0.01)
    swap(a, b)
    for v in a: hash = (hash * 31 + v.int) mod 1_000_003
  d = player.dice
  echo name, " ", how, " squeezed ", hash

for how in Dither: check("panel", panel(48, 30), 48, how)
for how in Dither: check("tree", initTree(900, 15, 11.5, 1.6, 0).shape, 30, how)
