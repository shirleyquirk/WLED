## Plays a dream file. This is the part that runs on a microcontroller, so it
## allocates nothing: the caller owns the file and the frames.
##
##   header   "DRMB", version 1, levels, flags, frames a second,
##            cells (u16), seven RGB colours (sRGB), one spare byte     32 bytes
##   shape    for each cell: above (u16), below (u16), 65535 = nobody;
##            zone in the low 4 bits, 16 = no left, 32 = no right        5 each
##   seed     "DRM1", levels, 0, rows in each of the four tables (4 x u16),
##            remembered share of each level (7 x u16)                  28 bytes
##            rows, sorted by key: key in the low 20 bits, then seven
##            4-bit weights                                              6 each
##
## All numbers are little-endian. Left and right are the cells before and after.
import dreambox

const
  FileHeader = 32
  CellBytes = 5
  SeedHeader* = 28
  RowBytes* = 6
  Nobody = 65535
  MostCells = 4096

type Player* = object
  cells*: int                     # 0 = nothing open
  levels: int
  rows: int                       # where the seed's rows start in the file
  first: array[Tables + 1, int]   # each table's first row, and the end
  target, now: Shares
  dice*: Dice

func u16(b: openArray[uint8]; at: int): int {.inline.} = b[at].int or b[at + 1].int shl 8

func reads(b: openArray[uint8]; at: int; text: string): bool =
  for i, c in text:
    if b[at + i] != uint8(c): return false
  true

func open*(p: var Player; file: openArray[uint8]): bool =
  ## Everything in the file is checked here, once, so `dream` needn't.
  p.cells = 0
  if file.len < FileHeader + SeedHeader or not file.reads(0, "DRMB") or file[4] != 1: return
  let
    cells = file.u16(8)
    levels = file[5].int
    seed = FileHeader + cells * CellBytes
  if cells < 1 or cells > MostCells or levels < 2 or levels > MaxLevels: return
  if file.len < seed + SeedHeader: return
  for i in 0 ..< cells:
    let
      above = file.u16(FileHeader + i * CellBytes)
      below = file.u16(FileHeader + i * CellBytes + 2)
    if above != Nobody and above >= i: return     # must be done already
    if below != Nobody and below >= cells: return
  if (file[FileHeader + 4] and 16) == 0: return   # nothing before the first
  if (file[seed - 1] and 32) == 0: return         # or after the last
  if not file.reads(seed, "DRM1") or file[seed + 4].int != levels: return
  for t in 0 ..< Tables: p.first[t + 1] = p.first[t] + file.u16(seed + 6 + 2 * t)
  p.rows = seed + SeedHeader
  if file.len != p.rows + p.first[Tables] * RowBytes: return
  for v in 0 ..< MaxLevels:
    p.target[v] = Real(file.u16(seed + 14 + 2 * v)) / 65535
    p.now[v] = p.target[v]
  p.levels = levels
  p.cells = cells
  true

func fps*(file: openArray[uint8]): int = file[7].int
func reversed*(file: openArray[uint8]): bool = (file[6] and 1) != 0
func colour*(file: openArray[uint8]; level, channel: int): uint8 = file[10 + 3 * level + channel]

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
      let
        at = FileHeader + cell * CellBytes
        up = file.u16(at)
        down = file.u16(at + 2)
        place = file[at + 4].int
        seen = key(
          me = old[cell].int,
          below = (if down == Nobody: Edge else: old[down].int),
          left = (if (place and 16) != 0: Edge else: new[cell - 1].int),
          above = (if up == Nobody: Edge else: new[up].int),
          right = (if (place and 32) != 0: Edge else: old[cell + 1].int),
          zone = place and 15)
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
