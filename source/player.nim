## Plays a dream file. This is the part that runs on a microcontroller.
##
##   header   "DRMB", version 3, levels, 0, frames a second, cells (u16), 0,
##            dither, shades (0 = show the levels as they are), 0,
##            lights (u16);
##            seven sRGB colours, for the shades or else the levels;
##            1 spare; how bright each level is, for dithering (7 x u16);
##            the level of each colour in the clip's palette (64);
##            the clip's size in bytes (u32), 0 = there's no clip        120 bytes
##   shape    for each cell: above, below, left, right (4 x u16, 65535 =
##            nobody), zone, place in an 8 x 8 pattern (x + 8 y)        10 each
##   lights   the cell of each light, as wired (u16), 65535 = off        2 each
##   seed     "DRM1", levels, 0, rows in each of the four tables (4 x u16),
##            remembered share of each level (7 x u16)                  28 bytes
##            rows, sorted by key: key in the low 20 bits, then seven
##            4-bit weights                                              6 each
##
## All numbers are little-endian.
## The clip is a GIF from gif.nim, in a file of its own: see stage.nim.
import dreambox

const
  FileHeader* = 120
  CellBytes = 10
  SeedHeader* = 28
  RowBytes* = 6
  Nobody = 65535
  MostCells = 4096

type Player* = object
  cells*: int                     # 0 = nothing open
  levels*: int
  lights*: int
  map: int                        # where the lights' cells start in the file
  rows: int                       # where the seed's rows start in the file
  first: array[Tables + 1, int]   # each table's first row, and the end
  target, now: Shares
  dice*: Dice

func u16(b: openArray[uint8]; at: int): int {.inline.} = b[at].int or b[at + 1].int shl 8

func reads(b: openArray[uint8]; at: int; text: string): bool =
  for i, c in text:
    if b[at + i] != uint8(c): return false
  true

func fps*(file: openArray[uint8]): int = max(1, file[7].int)
func dither*(file: openArray[uint8]): int = file[11].int
func shades*(file: openArray[uint8]): int = file[12].int
func colour*(file: openArray[uint8]; shade, channel: int): uint8 = file[16 + 3 * shade + channel]
func bright*(file: openArray[uint8]; level: int): Real = Real(file.u16(38 + 2 * level)) / 65535
func levelOf*(file: openArray[uint8]; ink: int): int = file[52 + ink].int
func clipSize*(file: openArray[uint8]): int = file.u16(116) or file.u16(118) shl 16

func neighbour(file: openArray[uint8]; cell, which: int): int {.inline.} =
  result = file.u16(FileHeader + cell * CellBytes + 2 * which)
  if result == Nobody: result = Off
func above*(file: openArray[uint8]; cell: int): int = file.neighbour(cell, 0)
func below*(file: openArray[uint8]; cell: int): int = file.neighbour(cell, 1)
func left*(file: openArray[uint8]; cell: int): int = file.neighbour(cell, 2)
func right*(file: openArray[uint8]; cell: int): int = file.neighbour(cell, 3)
func zone(file: openArray[uint8]; cell: int): int = file[FileHeader + cell * CellBytes + 8].int and 15
func pattern*(file: openArray[uint8]; cell: int): int = file[FileHeader + cell * CellBytes + 9].int

func open*(p: var Player; file: openArray[uint8]): bool =
  ## Everything in the file is checked here, once, so `dream` needn't.
  p.cells = 0
  if file.len < FileHeader + SeedHeader or not file.reads(0, "DRMB") or file[4] != 3: return
  let
    cells = file.u16(8)
    lights = file.u16(14)
    levels = file[5].int
    map = FileHeader + cells * CellBytes
    seed = map + lights * 2
  if cells < 1 or cells > MostCells or lights < 1 or lights > MostCells: return
  if levels < 2 or levels > MaxLevels or file.len < seed + SeedHeader: return
  for i in 0 ..< cells:                             # above and left must be done already
    if file.above(i) >= i or file.left(i) >= i: return
    if file.below(i) >= cells or file.right(i) >= cells: return
  for i in 0 ..< lights:
    if file.u16(map + 2 * i) != Nobody and file.u16(map + 2 * i) >= cells: return
  if file.shades == 1 or file.shades > MaxLevels: return
  if not file.reads(seed, "DRM1") or file[seed + 4].int != levels: return
  for t in 0 ..< Tables: p.first[t + 1] = p.first[t] + file.u16(seed + 6 + 2 * t)
  p.rows = seed + SeedHeader
  if file.len != p.rows + p.first[Tables] * RowBytes: return
  for v in 0 ..< MaxLevels:
    p.target[v] = Real(file.u16(seed + 14 + 2 * v)) / 65535
    p.now[v] = p.target[v]
  p.levels = levels
  p.cells = cells
  p.lights = lights
  p.map = map
  true

func cellOf*(p: Player; file: openArray[uint8]; light: int): int {.inline.} =
  result = file.u16(p.map + 2 * light)
  if result == Nobody: result = Off

func find(p: Player; file: openArray[uint8]; table, key: int): int =
  ## Where this key's row is, or -1.
  var (lo, hi) = (p.first[table], p.first[table + 1])
  while lo < hi:
    let
      mid = (lo + hi) div 2
      at = p.rows + mid * RowBytes
      k = file.u16(at) or (file[at + 2].int and 15) shl 16
    if k == key: return at
    if k < key: lo = mid + 1 else: hi = mid
  -1

func noise*(p: var Player; frame: var openArray[uint8]) =
  for i in 0 ..< p.cells: frame[i] = uint8(int(p.dice.roll * Real(p.levels)))

func dream*(p: var Player; file, old: openArray[uint8]; new: var openArray[uint8];
            live: openArray[uint8]; mix: Real) =
  ## One frame. `mix` is the share of cells taken from the live video.
  let heat = thermostat(p.target, p.now, p.levels)
  var tally: Shares
  for cell in 0 ..< p.cells:
    var v = 0
    if mix > 0 and p.dice.roll < mix: v = live[cell].int
    else:
      func at(frame: openArray[uint8]; c: int): int {.inline.} =
        if c == Off: Edge else: frame[c].int
      let seen = key(
        me = old[cell].int,
        below = old.at(file.below(cell)),
        left = new.at(file.left(cell)),
        above = new.at(file.above(cell)),
        right = old.at(file.right(cell)),
        zone = file.zone(cell))
      for t in 0 ..< Tables:                      # forget, until something's remembered
        let row = p.find(file, t, seen.low(t))
        if row < 0: continue
        var weights: Weights
        for q in 0 ..< p.levels:
          let b = file[row + 2 + (q + 1) div 2].int
          weights[q] = if q mod 2 == 0: b shr 4 else: b and 15
        v = weights.pick(heat, p.levels, p.dice)
        break
    new[cell] = uint8(v)
    tally[v] += 1
  p.now.ease(tally, p.cells, Settle)
