## Instructions a frame for each stage and for whole patches, on an emulated ESP32.
import core, effects, tree, hooks, pipeline, patch, patches
proc free(): uint32 {.importc: "esp_get_free_heap_size", header: "esp_system.h".}
proc cycles(): uint32 {.importc: "esp_cpu_get_cycle_count", header: "esp_cpu.h".}
proc nops() {.inline.} = {.emit: "for (int i = 0; i < 100; i++) __asm__ volatile(\"nop;nop;nop;nop;nop;nop;nop;nop;nop;nop\");".}
const
  map = static(treeMap(staticRead(treeFile)))     # stays in flash
  pals = static([palette([0x001030'u32, 0x0060a0, 0x20c0b0, 0x402080]), palette([0x200000'u32, 0xa01800, 0xff6000, 0xffd060]),
    palette([0xff2050'u32, 0xffa000, 0x20d060, 0x2060ff, 0xa030ff]), palette([0xffb060'u32, 0xffd8a0, 0xfff0d8, 0xffc070])])
var
  p: Player
  unit0: uint32
template time(n: int; body: untyped): uint32 =
  let t = cycles()
  for _ in 1 .. n: body
  (cycles() - t) div uint32(n)
proc say(name: string; t: uint32) =                         # the loop is 1,200 instructions
  echo "BENCH ", name, " ", uint64(t) * 1200 div unit0 div 1000, " thousand"
proc whole(name: string; patch: Patch) =
  var patch = patch
  let before = free()
  p.start(patch)
  let took = before.int - free().int
  for _ in 1 .. 3: p.play(patch, map, pals, 40_000)
  say name & ", heap " & $took & ",", time(4, p.play(patch, map, pals, 40_000))
proc NimMain() {.importc, cdecl.}
proc app_main() {.exportc, cdecl.} =
  NimMain()
  unit0 = time(4, nops())
  echo "BENCH player ", sizeof(Player)
  var c {.global.}, d {.global.}: Canvas
  var cells {.global.}: LightMap
  c.shape(cells, 30, 30)
  for i in 0 ..< 900: c.px[i] = Ink(r: luck(float32(i), 1), g: luck(float32(i), 2), b: luck(float32(i), 3), a: 1)
  say "trail 30", time(2, c.trail(d, 0.9, 1, 0.01))
  say "crush 30 diffused", time(4, c.crush(3, Diffused))
  say "crush 30 pattern", time(4, c.crush(3, Pattern))
  say "resize 30 to 12", time(4, (d = c.resized(12, 12)))
  let l = Mapping(way: Above, zoom: 1, turn: 0.1).look
  var sum = 0'f32
  say "square cells", time(2) do:
    for i in 0 ..< map.n:
      let (u, v) = l.at(map, i)
      sum += c.cell(u, v).g
  for swell in [0'f32, 1]:
    for size in [0.5'f32, 1, 1.5, 2.5]:
      say "dots of " & $size & " swell " & $swell, time(2) do:
        for i in 0 ..< map.n:
          let (u, v) = l.at(map, i)
          sum += c.see(Dots(size: size, soft: 1, swell: swell), u, v).g
  if sum < 0: echo sum
  for s in [Flat, sSea, sComet, sTwinkle, sRipples, sAurora, sFire]:
    var one = Patch(cells: 30, layers: @[layer(s)])
    whole $s & " canvas", one
    one.layers[0].straight = true
    whole $s & " straight", one
  for i, n in patchNames: whole "patch " & n, ready(i)
  echo "BENCH done"
