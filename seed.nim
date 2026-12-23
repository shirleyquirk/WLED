## A dream small enough for a microcontroller.
##
## A box's table is 9 MB, but almost all of it is empty or hardly ever used.
## A seed keeps the rows seen most often, six bytes each, sorted so they can
## be found by halving. It can dream but not learn. The format, and the
## dreaming, are in player.nim.
import dreambox, dither, gif, player

func squeeze*(box: Box; budget: int): seq[uint8] =
  ## The best seed of at most `budget` bytes.
  # Find how often a row must have been seen to earn its place.
  var seen: array[4096, int]                     # rows by sightings, all 4095+ together
  for t in 0 ..< Tables:
    for key in 0 ..< box.rows(t):
      seen[min(4095, box.sightings(t, key))] += 1
  var
    least = 4096
    room = (budget - SeedHeader) div RowBytes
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
  bytes & rows

type Look* = object
  ## Everything about how a dream is shown.
  colours*: array[MaxLevels, array[3, uint8]]
  bright*: array[MaxLevels, float]                 # of each level, for dithering
  shades*: int                                     # 0 = no dithering
  dither*: Dither
  fps*: int
  clump*: int                                      # lights to a cell
  reversed*: bool                                  # the first light is the last cell
  levelOf*: array[LoopInks, int]                   # for each colour of the clip
  clipSize*: int                                   # in bytes, 0 = there's no clip

func pack*(seed: seq[uint8]; shape: Shape; look: Look): seq[uint8] =
  ## A whole dream in one file.
  template word(v: int) =
    result.add uint8(v and 255)
    result.add uint8(v shr 8 and 255)
  result = @[68'u8, 82, 77, 66, 2, seed[4], uint8(ord(look.reversed)), uint8(look.fps)]
  word shape.len
  result.add [uint8(max(1, look.clump)), uint8(ord(look.dither)), uint8(look.shades), 0, 0, 0]
  for c in look.colours: result.add c
  result.add 0
  for v in look.bright: word int(max(0.0, min(1.0, v)) * 65535 + 0.5)
  for v in look.levelOf: result.add uint8(v)
  word look.clipSize
  word look.clipSize shr 16
  for i in 0 ..< shape.len:
    word(if shape.above[i] == Off: 0xFFFF else: shape.above[i])
    word(if shape.below[i] == Off: 0xFFFF else: shape.below[i])
    # The player takes left and right to be the lights before and after.
    result.add uint8(shape.zone[i] + (if shape.left[i] == Off: 16 else: 0) +
                     (if shape.right[i] == Off: 32 else: 0))
    result.add uint8((shape.x[i] and 7) + 8 * (shape.y[i] and 7))
  result.add seed
