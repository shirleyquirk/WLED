## The stage as a few plain functions, for WLED to call. `nimble build` turns this
## into C: see controller.nims. One show at a time. Its memory comes from malloc, so ask
## dreamNeeds() first and check there's plenty: Nim gives up if malloc fails.
##
## Call NimMain() once before anything else. If one of Nim's checks fails, such as an
## index out of bounds, the show closes and dreamProblem() says why. Left uncaught it
## would restart the controller, which would start the same dream again.
import stage

const build {.intdefine.} = 0       # 0 = unknown
proc dreamBuild(): int32 {.exportc.} = build

proc clipRead(at: int32; into: ptr uint8; bytes: int32): int32 {.importc, cdecl.}
  ## WLED's part: read the clip's file from byte `at`. Gives how many it got.

var
  current: Stage
  problem: string

when defined(nimPanics): {.error: "A failed check can't be caught with --panics:on".}

template careful(body: untyped) =
  try: body
  except CatchableError, Defect:
    if problem == "": problem = getCurrentExceptionMsg()     # what came first
    current = Stage()

proc fetch(at: int; into: var seq[uint8]): int =
  max(0, min(into.len, clipRead(at.int32, addr into[0], into.len.int32).int))

proc dreamNeeds(bytes, cells, lights: int32): int32 {.exportc, used.} =
  ## Memory for a dream file this big. `lights` is 0 without a clip.
  int32(bytes.int + bytesFor(cells.int, lights.int))

proc dreamRoom(bytes: int32): ptr uint8 {.exportc.} =
  ## Where to put the dream file. Then call dreamOpen().
  current = Stage()
  problem = ""
  current.file = newSeq[uint8](bytes)
  addr current.file[0]

proc dreamOpen(luck: uint32; clipSize: int32): int32 {.exportc.} =
  ## How many lights it's for, or 0 if it isn't a dream. `clipSize` is the
  ## size of the file that clipRead() reads, or 0.
  careful:
    if current.open(luck, clipSize.int, fetch): result = current.lights.int32

proc dreamClose() {.exportc.} = current = Stage()
proc dreamProblem(): cstring {.exportc.} = problem.cstring
  ## What went wrong since dreamRoom(), or "". After that there's nothing to show.
proc dreamFps(): int32 {.exportc.} =
  careful: result = current.fps.int32
proc dreamHasClip(): bool {.exportc.} = current.hasClip
proc dreamShades(): int32 {.exportc.} =
  careful: result = current.shades.int32

proc dreamStep(dreaming: uint8) {.exportc.} =
  ## One frame. 0 = just the clip, 255 = just the dream.
  careful: current.step(dreaming.int, fetch)

proc dreamRepaint(shade: int32; rgb: uint32) {.exportc.} =
  careful: current.repaint(shade.int, uint8(rgb shr 16 and 255), uint8(rgb shr 8 and 255), uint8(rgb and 255))
proc dreamOwnColours() {.exportc.} =
  careful: current.ownColours()

proc dreamColour(light: int32; fade: uint8): uint32 {.exportc.} =
  ## 0xRRGGBB, sRGB.
  careful:
    let c = current.colour(light.int, fade.int)
    result = c[0].uint32 shl 16 or c[1].uint32 shl 8 or c[2].uint32
