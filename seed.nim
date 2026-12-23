## A dream small enough for a microcontroller.
##
## A box's table is 9 MB, but almost all of it is empty or hardly ever used.
## A seed keeps the rows seen most often, six bytes each, sorted so they can
## be found by halving. It can dream but not learn.
##
##   header   "DRM1", levels, 0, then rows in each of the four tables (4 x u16)
##   target   remembered share of each level (7 x u16, out of 65535)
##   rows     key in the low 20 bits, then seven 4-bit weights: 48 bits
##
## All numbers are little-endian.
import dreambox

const
  RowBytes = 6
  Header = 28                     # bytes before the first row

type
  Seed* = object
    bytes*: seq[uint8]            # exactly what goes in the file
    levels: int
    first: array[Tables + 1, int]         # where each table's rows start, and the end
    target: Shares                # brightness it remembers
    now: Shares                   # brightness of the dream in progress

func u16(b: seq[uint8]; at: int): int = b[at].int or b[at + 1].int shl 8

func load*(bytes: sink seq[uint8]): Seed =
  ## A seed from a file's bytes. `levels` is 0 if it isn't one.
  if bytes.len < Header or bytes[0] != 68 or bytes[1] != 82 or bytes[2] != 77 or
     bytes[3] != 49: return
  for t in 0 ..< Tables: result.first[t + 1] = result.first[t] + bytes.u16(6 + 2 * t)
  if bytes.len != Header + result.first[Tables] * RowBytes: return
  result.levels = bytes[4].int
  for v in 0 ..< MaxLevels:
    result.target[v] = bytes.u16(14 + 2 * v) / 65535
    result.now[v] = result.target[v]
  result.bytes = bytes

func squeeze*(box: Box; budget: int): Seed =
  ## The best seed of at most `budget` bytes.
  # Find how often a row must have been seen to earn its place.
  var seen: array[4096, int]                     # rows by sightings, all 4095+ together
  for t in 0 ..< Tables:
    for key in 0 ..< box.rows(t):
      seen[min(4095, box.sightings(t, key))] += 1
  var
    least = 4096
    room = (budget - Header) div RowBytes
  while least > 4 and room - seen[least - 1] >= 0:
    dec least
    room -= seen[least]
  var
    rows: seq[uint8]
    count: array[Tables, int]
  for t in 0 ..< Tables:
    for key in 0 ..< box.rows(t):
      let total = box.sightings(t, key)
      if total == 0 or (total < least and t < Tables - 1): continue     # always keep the last resort
      inc count[t]
      var top = 0
      for v in 0 ..< box.levels: top = max(top, box.weight(t, key, v))
      rows.add uint8(key and 255)
      rows.add uint8(key shr 8 and 255)
      var
        held = key shr 16                        # the key's last 4 bits share a byte
        bits = 4
      for v in 0 ..< MaxLevels:
        let w = if v < box.levels: box.weight(t, key, v) else: 0
        # Rare is not never: keep a weight of 1 unless it's below 1 in 60.
        let small = max((w * 30 + top) div (2 * top), if w * 60 > top: 1 else: 0)
        held = held or small shl bits
        bits += 4
        if bits == 8:
          rows.add uint8(held)
          held = 0
          bits = 0
  var bytes = @[68'u8, 82, 77, 49, uint8(box.levels), 0]
  for n in count:
    bytes.add uint8(n and 255)
    bytes.add uint8(n shr 8)
  for v in 0 ..< MaxLevels:
    let share = int(box.remembered[v] * 65535 + 0.5)
    bytes.add uint8(share and 255)
    bytes.add uint8(share shr 8)
  load(bytes & rows)

func find(s: Seed; table, key: int): int =
  ## Where this key's row starts, or -1.
  var (lo, hi) = (s.first[table], s.first[table + 1])
  while lo < hi:
    let
      mid = (lo + hi) div 2
      at = Header + mid * RowBytes
      k = s.bytes[at].int or s.bytes[at + 1].int shl 8 or (s.bytes[at + 2].int and 15) shl 16
    if k == key: return at
    if k < key: lo = mid + 1 else: hi = mid
  -1

func weight(s: Seed; at, v: int): int {.inline.} =
  let b = s.bytes[at + 2 + (v + 1) div 2].int
  if v mod 2 == 0: b shr 4 else: b and 15

proc dream*(s: var Seed; shape: Shape; old: Frame; new: var Frame; live: Frame;
            mix: float; d: var Dice) =
  let heat = thermostat(s.target, s.now, s.levels)
  var tally: Shares
  for cell in 0 ..< new.len:
    var v = 0
    if mix > 0 and d.roll < mix: v = live[cell].int
    else:
      let key = look(shape, old, new, cell)
      for t in 0 ..< Tables:
        let at = s.find(t, key.low(t))
        if at < 0: continue
        var total = 0.0
        for q in 0 ..< s.levels: total += s.weight(at, q).float * heat[q]
        var left = d.roll * total
        while v < s.levels - 1:
          let w = s.weight(at, v).float * heat[v]
          if left < w: break
          left -= w
          inc v
        break
    new[cell] = v.uint8
    tally[v] += 1
  s.now.ease(tally, new.len, Settle)
