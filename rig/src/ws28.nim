## Decodes the WS28xx signal from logic-analyser samples: one byte per sample,
## one bit per channel. Pure code, no hardware.

type
  Timing* = object            ## nanoseconds, over every bit seen
    t0hMin*, t0hMax*, t1hMin*, t1hMax*, periodMin*, periodMax*: int
  Frame* = object
    startNs*: int
    bytes*: seq[byte]
    strayBits*: int           ## bits left over after the last whole byte
  Decoded* = object
    frames*: seq[Frame]
    timing*: Timing
    badPulses*: int           ## high pulses too short or long to be a bit
    idleHigh*: bool           ## the line rested high, which a strip reads as data

const
  minHighNs = 100
  splitNs = 500               ## shorter high pulse is a 0, longer is a 1
  maxHighNs = 1500
  latchNs = 50_000            ## low for this long ends a frame

func widen(lo, hi: var int; v: int) =
  if lo == 0 or v < lo: lo = v
  if v > hi: hi = v

func decode*(samples: openArray[byte]; channel: range[0..7]; hz: int): Decoded =
  ## Frames cut off by the start or end of the capture are left out.
  func ns(n: int): int = int(int64(n) * 1_000_000_000 div hz)
  let mask = 1'u8 shl channel
  var
    frame: Frame
    acc, bits = 0
    open = false              # inside a frame whose start we saw
    lowFrom = 0               # sample where the line last went low
    rise = -1                 # sample where the current high pulse began
    prevRise = -1
    i = 0
  # A capture can begin in the middle of a frame, so wait for one latch first.
  var synced = false
  while i < samples.len:
    let high = (samples[i] and mask) != 0
    if high and rise < 0:
      let gap = ns(i - lowFrom)
      if gap >= latchNs:
        synced = true
        if open:
          frame.strayBits = bits
          result.frames.add frame
        frame = Frame(startNs: ns(i))
        acc = 0; bits = 0; prevRise = -1
        open = true
      rise = i
    elif not high and rise >= 0:
      let width = ns(i - rise)
      if width > latchNs: result.idleHigh = true
      if synced:
        if width < minHighNs or width > maxHighNs: inc result.badPulses
        else:
          let one = width > splitNs
          if one: widen(result.timing.t1hMin, result.timing.t1hMax, width)
          else: widen(result.timing.t0hMin, result.timing.t0hMax, width)
          if prevRise >= 0:
            widen(result.timing.periodMin, result.timing.periodMax, ns(rise - prevRise))
          prevRise = rise
          acc = (acc shl 1) or int(one)
          inc bits
          if bits == 8:
            frame.bytes.add byte(acc)
            acc = 0; bits = 0
      rise = -1
      lowFrom = i
    inc i
  if rise >= 0 and ns(samples.len - rise) > latchNs: result.idleHigh = true
  if open and rise < 0 and ns(samples.len - lowFrom) >= latchNs:
    frame.strayBits = bits
    result.frames.add frame

func encode*(bytes: openArray[byte]; channel: range[0..7]; hz: int;
             t0h = 300; t1h = 800; period = 1250; latch = 300_000): seq[byte] =
  ## Makes the samples for one frame, between two latches. For tests.
  func n(ns: int): int = int((int64(ns) * hz + 500_000_000) div 1_000_000_000)
  let mask = 1'u8 shl channel
  for _ in 0 ..< n(latch): result.add 0
  for b in bytes:
    for k in countdown(7, 0):
      let h = n(if ((b shr k) and 1) == 1: t1h else: t0h)
      for _ in 0 ..< h: result.add mask
      for _ in h ..< n(period): result.add 0
  for _ in 0 ..< n(latch): result.add 0
