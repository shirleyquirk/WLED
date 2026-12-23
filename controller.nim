## The player as a few plain functions, for WLED to call. This is what becomes
## C++: see controller.nims. One dream at a time. To C++, each openArray is a
## pointer and then a length.
import dreambox, player

var current: Player

proc dreamOpen(file: openArray[uint8]; luck: uint32): int32 {.exportc.} =
  ## How many lights it has, or 0 if it isn't a dream.
  current.dice = initDice(luck)
  if current.open(file): current.cells.int32 else: 0

proc dreamNoise(frame: var openArray[uint8]) {.exportc.} = current.noise(frame)

proc dreamStep(file, last: openArray[uint8]; next: var openArray[uint8]) {.exportc.} =
  current.dream(file, last, next, last, 0)

proc dreamColour(file: openArray[uint8]; level: int32): uint32 {.exportc.} =
  ## 0xRRGGBB, sRGB.
  file.colour(level.int, 0).uint32 shl 16 or file.colour(level.int, 1).uint32 shl 8 or
    file.colour(level.int, 2).uint32

proc dreamSpeed(file: openArray[uint8]): int32 {.exportc.} =
  ## Frames a second, negative if the string runs from the last cell.
  let fps = max(1, file.fps).int32
  if file.reversed: -fps else: fps
