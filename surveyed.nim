## Checks that the first real tree still comes out right: nim c -r surveyed.nim
## Its owner confirmed the order and directions by watching it, and measured it
## at about 100 cm high and 120 across.
import std/[os, strutils]
import blink, lay, survey

proc dots(name: string): seq[Seen] =
  for line in lines(currentSourcePath.parentDir / "trees/first" / name):
    let p = line.splitWhitespace
    if p[0] != "#":
      result.add Seen(light: parseInt(p[0]), x: parseFloat(p[1]), y: parseFloat(p[2]), glow: parseFloat(p[3]))

let
  s = survey([dots("front.dots"), dots("side.dots")].`@`, [300, 300, 300])
  places = s.spots
  high = s.tall * 1500 / 900
proc down(n: int): bool = places[n * 300 + 299].down > places[n * 300 + 60].down
proc middle(n: int): float = (places[n * 300 + 60].down + places[n * 300 + 299].down) / 2

doAssert middle(0) < middle(2) and middle(2) < middle(1), "top to bottom: strings 1, 3, 2"
doAssert not down(0) and down(1) and down(2), "string 1 runs up, the others down"
doAssert s.strands[0].way < 0 and s.strands[1].way > 0 and s.strands[2].way > 0
doAssert s.strands[0].a in 28 .. 56 and s.strands[1].a <= 14 and s.strands[2].a in 28 .. 44, "loose ends"
doAssert abs(high - 100) < 5 and abs(2 * s.broad * high - 118) < 6, "size"
doAssert s.error < 0.6
echo "The first tree comes out right."
