## nim c -d:release -r terminal.nim [fire|sea] [width] [none|bayer|noise|floyd|atkinson|golden|string|time] [shades]
import std/[os, strutils, times]
import dreambox, dither, scenes

const colour = [16, 52, 88, 130, 208, 214, 230]

proc arg(i: int; default: string): string =
  if paramCount() >= i: paramStr(i) else: default

let
  scene = parseEnum[Scene](arg(1, "fire"))
  w = arg(2, "64").parseInt
  h = (w * 5 div 8 + 1) div 2 * 2                # two pixels per character cell
  how = parseEnum[Dither](arg(3, "none"))
  shape = panel(w, h)
  shades = clamp(arg(4, "7").parseInt, 2, MaxLevels)
var
  d = initDice(uint32(epochTime().int64 and 0x7fffffff))
  show = initShow(scene)
  picture = initPicture(w, h)
  old, new, view, next, shown = newSeq[uint8](w * h)
  debt: Debt
  box = newBox(shape)

for _ in 1 .. 150: show.next(picture, d)           # let it catch
picture.cells.dither(old, box.levels, None, shape, debt, d)
for _ in 1 .. 1200:                              # watch
  show.next(picture, d)
  picture.cells.dither(new, box.levels, None, shape, debt, d)
  box.learn(old, new)
  swap(old, new)

view.noise(d, box.levels)                       # forget the last frame: static
stdout.write "\e[2J"
while true:                                      # dream, until ctrl-c
  box.dream(view, next, old, 0, d)
  swap(view, next)
  for i, v in view: picture.cells[i] = v.float / float(box.levels - 1)
  picture.cells.dither(shown, shades, how, shape, debt, d)
  var text = "\e[H"
  for y in countup(0, h - 1, 2):
    for x in 0 ..< w:
      let
        a = shown[y * w + x].int * colour.high div (shades - 1)
        b = shown[(y + 1) * w + x].int * colour.high div (shades - 1)
      text.add "\e[38;5;" & $colour[a] & ";48;5;" & $colour[b] & "m▀"
    text.add "\e[0m\n"
  stdout.write text
  stdout.flushFile
  sleep 40
