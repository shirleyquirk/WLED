## The player, for the page: the same code as on a board, built for WebAssembly by build.py.
##
## The page makes a new one of these for each patch, so memory is never given back.
import ../player
{.push raises: [].}

const Most = 65536
var
  input: array[Most, byte]       ## the page puts the lights' places here, then the patch
  p: Player
  refusal: Refusal
  x, y: seq[float32]

proc inputAt(): ptr byte {.exportc.} = addr input[0]

proc setPlaces(count: int32) {.exportc.} =
  ## So many x, then so many y, as 32-bit fractions.
  let numbers = cast[ptr UncheckedArray[float32]](addr input[0])
  for i in 0 ..< count:
    x.add numbers[i]
    y.add numbers[count + i]

proc loadPatch(count, room: int32): bool {.exportc.} =
  refusal = p.load(input.toOpenArray(0, count - 1), x, y, room)
  refusal.why.len == 0

proc refusedStep(): int32 {.exportc.} = int32(refusal.step)
proc refusedWhy(): cstring {.exportc.} = cstring(refusal.why)
proc bytesHeld(): int32 {.exportc.} = int32(p.bytes)

proc knobCount(): int32 {.exportc.} = int32(p.knobs.len)
proc knobName(k: int32): cstring {.exportc.} = cstring(p.knobs[k].name)
proc knobPart(k, part: int32): float32 {.exportc.} =
  ## Where it is, its lowest and its highest.
  case part
  of 0: p.knobs[k].now
  of 1: p.knobs[k].low
  else: p.knobs[k].high
proc turnKnob(k: int32; to: float32) {.exportc.} =
  p.knobs[k].now = max(p.knobs[k].low, min(p.knobs[k].high, to))

proc showFrame(ms: float64): ptr Rgba {.exportc.} =
  ## The colours so many milliseconds in: four 32-bit fractions for each light.
  p.frame(int64(ms * 1000))
  addr p.colours[0]
