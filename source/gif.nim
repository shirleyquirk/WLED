## Packs a recording into an animated GIF, which WLED 16 can play by itself: its
## Image effect gives light number y * width + x the colour at (x, y).
##
## The whole loop shares one small palette, chosen by median cut: keep halving
## the box of colours that matters most. Then each frame is LZW, as in 1987.
import std/algorithm
import lzw, packets               # packets for Bytes

const
  Bits = 6                        # 64 colours
  LoopInks* = 1 shl Bits
  LoopHeader* = 13 + LoopInks * 3   # where the frames start

type
  Loop* = object
    width*, height*: int
    palette*: array[LoopInks, array[3, uint8]]
    frames*: seq[Bytes]           # a palette number for each light
    delays*: seq[int]             # how long each one shows, in 1/100 s
  Shade = object                  # a colour, to five bits a channel
    at: array[3, int]             # those five bits
    sum: array[3, float]          # of the real colours that fell here
    count: float

func bin(r, g, b: uint8): int = r.int shr 3 shl 10 or g.int shr 3 shl 5 or b.int shr 3

func widest(shades: openArray[Shade]): (int, float) =
  ## The channel a box spreads over most, and how much that matters.
  var count = 0.0
  for s in shades: count += s.count
  for c in 0 .. 2:
    var (lo, hi) = (31, 0)
    for s in shades:
      lo = min(lo, s.at[c])
      hi = max(hi, s.at[c])
    let matters = float(hi - lo) * float(hi - lo) * count
    if matters > result[1]: result = (c, matters)

func initLoop*(frames: seq[Bytes]; delays: seq[int]; width, height: int): Loop =
  ## `frames` are three bytes a light.
  result.width = width
  result.height = height
  result.delays = delays
  var bins = newSeq[Shade](1 shl 15)
  for f in frames:
    for i in countup(0, f.len - 3, 3):
      let b = bin(f[i], f[i + 1], f[i + 2])
      bins[b].count += 1
      for c in 0 .. 2: bins[b].sum[c] += f[i + c].float
  var shades: seq[Shade]
  for b, s in bins.mpairs:
    if s.count > 0:
      s.at = [b shr 10, b shr 5 and 31, b and 31]
      shades.add s

  var boxes = @[(0, shades.len)]                    # from, to
  while boxes.len < LoopInks:
    var
      most = 0.0
      which, channel = 0
    for i, (a, b) in boxes:
      let (c, matters) = shades.toOpenArray(a, b - 1).widest
      if matters > most: (most, which, channel) = (matters, i, c)
    if most == 0: break                             # every box is one colour
    let (a, b) = boxes[which]
    var part = shades[a ..< b]
    part.sort(proc(x, y: Shade): int = cmp(x.at[channel], y.at[channel]))
    var total, sum = 0.0
    for s in part: total += s.count
    var cut = 0
    while cut < part.len - 1 and (cut == 0 or sum + part[cut].count / 2 < total / 2):
      sum += part[cut].count
      inc cut
    for i, s in part: shades[a + i] = s
    boxes[which] = (a, a + cut)
    boxes.add (a + cut, b)

  var number = newSeq[uint8](1 shl 15)
  for i, (a, b) in boxes:
    var
      sum: array[3, float]
      count = 0.0
    for s in shades.toOpenArray(a, b - 1):
      number[s.at[0] shl 10 or s.at[1] shl 5 or s.at[2]] = uint8(i)
      count += s.count
      for c in 0 .. 2: sum[c] += s.sum[c]
    for c in 0 .. 2: result.palette[i][c] = uint8(int(sum[c] / max(count, 1.0) + 0.5))
  for f in frames:
    var frame = newSeq[uint8](f.len div 3)
    for i in 0 ..< frame.len: frame[i] = number[bin(f[i * 3], f[i * 3 + 1], f[i * 3 + 2])]
    result.frames.add frame

func lzw(gif: var Bytes; frame: Bytes) =
  ## Known runs are a tree: each has a first child, and children have siblings.
  const
    Clear = LoopInks
    Stop = LoopInks + 1
  var
    child, sibling: array[MostCodes, int]
    last: array[MostCodes, uint8]
    used, size: int
    held, bits = 0
    chunk: Bytes
  template flush() =
    gif.add uint8(chunk.len)
    gif.add chunk
    chunk = @[]
  template put(code: int) =
    held = held or code shl bits
    bits += size
    while bits >= 8:
      chunk.add uint8(held and 255)
      held = held shr 8
      bits -= 8
      if chunk.len == 255: flush()
  template restart() =
    put Clear
    for i in 0 ..< MostCodes: child[i] = 0
    used = Stop + 1
    size = Bits + 1
  gif.add uint8(Bits)
  size = Bits + 1
  restart()
  var run = frame[0].int
  for i in 1 ..< frame.len:
    let v = frame[i]
    var next = child[run]
    while next != 0 and last[next] != v: next = sibling[next]
    if next != 0:
      run = next
      continue
    put run
    if used < MostCodes:
      last[used] = v
      sibling[used] = child[run]
      child[run] = used
      if used == 1 shl size: inc size
      inc used
    else: restart()
    run = v.int
  put run
  if used == 1 shl size and size < 12: inc size    # the reader has just learned one more
  put Stop
  if bits > 0: chunk.add uint8(held and 255)
  if chunk.len > 0: flush()
  gif.add 0

func gif*(loop: Loop): Bytes =
  var file: Bytes
  template text(s: string) = (for c in s: file.add uint8(c))
  template word(v: int) =
    file.add uint8(v and 255)
    file.add uint8(v shr 8 and 255)
  text "GIF89a"
  word loop.width
  word loop.height
  file.add [uint8(0xF0 or Bits - 1), 0, 0]          # one palette for everything
  for ink in loop.palette: file.add ink
  file.add [0x21'u8, 0xFF, 11]
  text "NETSCAPE2.0"
  file.add [3'u8, 1, 0, 0, 0]                       # for ever
  for i, frame in loop.frames:
    file.add [0x21'u8, 0xF9, 4, 4]                  # leave each frame in place
    word loop.delays[i]
    file.add [0'u8, 0, 0x2C, 0, 0, 0, 0]
    word loop.width
    word loop.height
    file.add 0
    file.lzw frame
  file.add 0x3B
  file

func thin*(frames: seq[Bytes]; delays: seq[int]; step: int): (seq[Bytes], seq[int]) =
  ## Every `step`th frame, each shown for longer.
  for i, f in frames:
    if i mod step == 0:
      result[0].add f
      result[1].add delays[i]
    else: result[1][^1] += delays[i]

func sides*(lights: int): (int, int) =
  ## The squarest picture with exactly this many pixels.
  result = (lights, 1)
  for h in 2 .. lights:
    if h * h > lights: break
    if lights mod h == 0: result = (lights div h, h)

func frameAt*(file: openArray[uint8]; at: var int; delay: var int; dst: var openArray[uint8];
              starts: var openArray[int32]): bool =
  ## The next frame of a file made here, from byte `at`, which moves past it.
  ## False at the end, or if anything's amiss.
  while at + 10 < file.len:
    if file[at] == 0x21:                            # an extension: only the delay matters
      if file[at + 1] == 0xF9: delay = max(2, file[at + 4].int or file[at + 5].int shl 8)
      at += 2
      while at < file.len and file[at] != 0: at += file[at].int + 1
      inc at
    elif file[at] == 0x2C:
      at += 10
      return file[at] == uint8(Bits) and file.unpack(at, dst, starts) == dst.len
    else: return false
  false

func loopHeader*(file: openArray[uint8]; palette: var array[LoopInks, array[3, uint8]]): int =
  ## How many lights it's for, or 0 if it wasn't made here.
  if file.len < LoopHeader or file[0] != 0x47 or file[1] != 0x49 or file[2] != 0x46: return 0
  if file[10] != uint8(0xF0 or Bits - 1): return 0
  for i in 0 ..< LoopInks:
    for c in 0 .. 2: palette[i][c] = file[13 + i * 3 + c]
  result = (file[6].int or file[7].int shl 8) * (file[8].int or file[9].int shl 8)
  if result > 4096: result = 0

func opened*(file: Bytes): Loop =
  ## Reads back a file made here. Anything else gives a loop with no frames.
  let lights = file.loopHeader(result.palette)
  if lights == 0: return
  result.width = file[6].int or file[7].int shl 8
  result.height = lights div result.width
  var
    at = LoopHeader
    delay = 4
    starts = newSeq[int32](lights + 1)
    frame = newSeq[uint8](lights)
  while file.frameAt(at, delay, frame, starts):
    result.frames.add frame
    result.delays.add delay
