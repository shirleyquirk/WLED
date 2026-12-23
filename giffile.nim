## Reads anybody's GIF, a frame at a time, for a page that has no other way to
## (browsers only open GIFs frame by frame on secure pages).
import lzw, packets

type GifFile* = object
  w*, h*: int
  shades*: Bytes                  # the picture so far: red, green, blue, opaque
  delay*: int                     # how long to show it, in 1/100 s
  file: Bytes
  at, start: int
  common: seq[array[3, uint8]]
  undo: Bytes                     # what to go back to before the next frame
  starts: seq[int32]

func word(g: GifFile; at: int): int = g.file[at].int or g.file[at + 1].int shl 8

func palette(g: var GifFile; flags: uint8): seq[array[3, uint8]] =
  if (flags and 0x80) == 0: return
  for _ in 0 ..< 2 shl (flags and 7).int:
    if g.at + 2 >= g.file.len: return
    result.add [g.file[g.at], g.file[g.at + 1], g.file[g.at + 2]]
    g.at += 3

func blank(g: GifFile): Bytes =
  result = newSeq[uint8](g.w * g.h * 4)
  for i in countup(3, result.high, 4): result[i] = 255      # black, for lights

func rewind*(g: var GifFile) =
  g.at = g.start
  g.shades = g.blank
  g.undo = @[]

func readGif*(file: Bytes): GifFile =
  ## `w` is 0 if it can't be read.
  if file.len < 14 or file[0] != 0x47 or file[1] != 0x49 or file[2] != 0x46: return
  result.file = file
  let (w, h) = (result.word(6), result.word(8))
  if w * h == 0 or w * h > 4_000_000: return
  result.at = 13
  result.common = result.palette(file[10])
  result.start = result.at
  result.w = w
  result.h = h
  result.starts = newSeq[int32](MostCodes)
  result.rewind

func next*(g: var GifFile): bool =
  ## The next frame, or false at the end.
  var
    clearAs = -1                                    # the see-through colour, if any
    way = 0
    delay = 10
  if g.undo.len > 0:
    g.shades = g.undo
    g.undo = @[]
  while g.at + 10 < g.file.len:
    if g.file[g.at] == 0x21:
      if g.file[g.at + 1] == 0xF9:
        let flags = g.file[g.at + 3].int
        way = flags shr 2 and 7
        delay = g.word(g.at + 4)
        clearAs = if (flags and 1) != 0: g.file[g.at + 6].int else: -1
      g.at += 2
      while g.at < g.file.len and g.file[g.at] != 0: g.at += g.file[g.at].int + 1
      inc g.at
      continue
    if g.file[g.at] != 0x2C: return false
    let
      (left, top, w, h) = (g.word(g.at + 1), g.word(g.at + 3), g.word(g.at + 5), g.word(g.at + 7))
      flags = g.file[g.at + 9]
    g.at += 10
    let own = g.palette(flags)
    let colours = if own.len > 0: own else: g.common
    if w * h == 0 or w * h > 4_000_000: return false
    var dots = newSeq[uint8](w * h)
    let n = g.file.unpack(g.at, dots, g.starts)
    if way == 3: g.undo = g.shades                  # put back what was there
    var lines: seq[int]                             # interlaced: every 8th, then between
    if (flags and 0x40) != 0:
      for (first, step) in [(0, 8), (4, 8), (2, 4), (1, 2)]:
        for y in countup(first, h - 1, step): lines.add y
    for i in 0 ..< n:
      let
        x = left + i mod w
        row = i div w
        y = top + (if lines.len > 0: lines[row] else: row)
      if dots[i].int != clearAs and dots[i].int < colours.len and x < g.w and y < g.h:
        for c in 0 .. 2: g.shades[(y * g.w + x) * 4 + c] = colours[dots[i]][c]
    if way == 2:                                    # wipe its place afterwards
      g.undo = g.shades
      for y in top ..< min(g.h, top + h):
        for x in left ..< min(g.w, left + w):
          for c in 0 .. 2: g.undo[(y * g.w + x) * 4 + c] = 0
    g.delay = if delay < 2: 10 else: delay          # as browsers do
    return true
  false
