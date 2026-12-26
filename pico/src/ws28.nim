## Decodes the WS28xx signal from pulse widths. Pure code, no hardware.
{.push raises: [].}
type
  Range* = object
    lo*, hi*: int32
  Decoder* = object
    hz: int64
    zeroHigh*, oneHigh*, period*: Range  ## nanoseconds, over every bit seen
    badPulses*: int           ## high pulses too short or long to be a bit
    acc, bits*: int
  Step* = tuple[gotByte, frameEnd: bool]

const
  minHighNs = 100
  splitNs = 500               ## a shorter high pulse is a 0, a longer one a 1
  maxHighNs = 1500
  latchNs* = 50_000           ## low for this long ends a frame
  # Cycles the capture program spends outside its two counting loops.
  highExtra = 5
  lowExtra = 1

func add(r: var Range; v: int32) =
  if r.lo == 0 or v < r.lo: r.lo = v
  if v > r.hi: r.hi = v

func initDecoder*(hz: uint32): Decoder = Decoder(hz: hz.int64)

func step*(d: var Decoder; word: uint32; value: var byte): Step =
  ## Takes one word of a capture (see hal.h). After the end of a frame, d.bits
  ## says how many bits were left over; the caller sets it back to 0.
  func ns(cycles, hz: int64): int32 = int32(min(cycles * 1_000_000_000 div hz, int32.high))
  let
    high = ns(int64(word shr 22) * 2 + highExtra, d.hz)
    low = ns(int64(word and 0x3FFFFF) * 2 + lowExtra, d.hz)
  result.frameEnd = low >= latchNs
  if high < minHighNs or high > maxHighNs: (inc d.badPulses; return)
  let one = high > splitNs
  if one: d.oneHigh.add high else: d.zeroHigh.add high
  if not result.frameEnd: d.period.add high + low
  d.acc = (d.acc shl 1 or int(one)) and 255
  inc d.bits
  if d.bits == 8:
    value = byte(d.acc)
    d.bits = 0
    result.gotByte = true
{.pop.}
