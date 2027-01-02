## Plays every patch in Guide.hs on the emulated ESP32: what it costs, and whether the colours are right.
## After `make player`: animation/bench/run.sh graph/playerbench.nim
import std/[os, strutils]
import player

const
  build = currentSourcePath().parentDir / "build"
  Frames = 3
  names = ["oneDot", "sway", "twoDots", "manyDots", "spin", "ring", "blurred", "comet", "hill", "snake", "sweep", "runner", "rings", "glass", "curves", "holes", "spots", "ball", "flowers"]
  patches = static:
    var a: array[names.len, string]
    for i, n in names: a[i] = staticRead(build / n & ".patch")
    a
  lights = static(staticRead(build / "lights.txt").strip.countLines)
  rights = static:
    var a: array[names.len, string]
    for i, n in names: a[i] = staticRead(build / n & ".colours")[0 ..< Frames * lights * 16]
    a
  places = static:
    var a: array[2, array[lights, float32]]
    let numbers = staticRead(build / "lights.txt").splitWhitespace
    for i, n in numbers: a[i mod 2][i div 2] = float32(n.parseFloat)
    a

proc cycles(): uint32 {.importc: "esp_cpu_get_cycle_count", header: "esp_cpu.h".}
proc freeBytes(): uint32 {.importc: "esp_get_free_heap_size", header: "esp_system.h".}
{.emit: "/*INCLUDESECTION*/#include \"freertos/FreeRTOS.h\"\n#include \"freertos/task.h\"".}
proc stackLeft(task: pointer): uint32 {.importc: "uxTaskGetStackHighWaterMark", nodecl.}
proc nops() {.inline.} =
  {.emit: "for (int i = 0; i < 100; i++) __asm__ volatile(\"nop;nop;nop;nop;nop;nop;nop;nop;nop;nop\");".}

proc NimMain() {.importc, cdecl.}

proc measure(i: int; unit: uint32) =
  var p: Player
  let before = freeBytes()
  template thousands(body: untyped): uint64 =
    let t = cycles()
    body
    uint64(cycles() - t) * 1200 div unit div 1000
  var refusal: Refusal
  let loading = thousands:
    refusal = p.load(patches[i].toOpenArrayByte(0, patches[i].high), places[0], places[1], 200_000)
  if refusal.why != "":
    echo "BENCH ", names[i], " refused at step ", refusal.step, ": ", refusal.why
    return
  var wrong, most = 0
  for f in 0 ..< Frames:
    let took = thousands: p.frame(3_000_000 + 40_000 * f)
    most = max(most, int(took))
    for j, c in p.colours:
      for k, v in [c.r, c.g, c.b, c.a]:
        var want: float32
        copyMem(addr want, addr rights[i][16 * (f * lights + j) + 4 * k], 4)
        if abs(v - want) > 0.5'f32 / 255:
          inc wrong
          break
  echo "BENCH ", names[i], ": ", most, " thousand a frame, ", loading, " thousand to load, ", before - freeBytes(), " bytes, ",
    wrong, " of ", Frames * lights, " lights differ"

proc app_main() {.exportc, cdecl.} =
  NimMain()
  let start = cycles()
  for _ in 1 .. 4: nops()
  let unit = (cycles() - start) div 4          # 1,200 instructions
  echo "BENCH ", freeBytes(), " bytes free at the start"
  for i in 0 ..< names.len: measure(i, unit)
  echo "BENCH stack never used: ", stackLeft(nil), " of 40960"
  echo "BENCH done"
