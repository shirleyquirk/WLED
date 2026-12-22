## Does every target dream the same dream? Compare the output of
##   nim c -r same.nim    and    nim js -d:nodejs -r same.nim
import dreambox, dither
var
  d = initDice(1234)
  a, b, c = initGrid[uint8](48, 30)
  light = initGrid[float](48, 30)
  hash = 7
for how in Dither:
  let box = newBox(5)
  a.noise(d, 5)
  for t in 0 ..< 200:                            # a drifting blob, no sin or exp
    for y in 0 ..< 30:
      for x in 0 ..< 48:
        let (u, v) = ((x + t) mod 48 - 24, y - 15)
        light[x, y] = 40 / float(40 + u * u + v * v)
    light.dither(b, 5, how, d)
    box.learn(a, b)
    swap(a, b)
  for _ in 0 ..< 200:
    box.dream(a, b, c, 0.01, d)
    swap(a, b)
    for v in a.cells: hash = (hash * 31 + v.int) mod 1_000_003
  echo how, " ", hash
