const lib {.strdefine.} = "none"
proc printf(f: cstring) {.importc, header: "<stdio.h>", varargs.}
proc cycles(): uint32 {.importc: "esp_cpu_get_cycle_count", header: "esp_cpu.h".}
proc free8(): cint {.importc: "esp_get_free_heap_size", header: "esp_system.h".}
proc vTaskDelay(t: uint32) {.importc, header: "freertos/task.h".}
{.emit: "/*INCLUDESECTION*/\n#include \"freertos/FreeRTOS.h\"".}
const text = staticRead("state.json")
type St = object
  bri, fx, sx: int32
var s: St
var held: cint
when lib == "std":
  import std/json
  proc parse(t: string): bool =
    try:
      let j = parseJson(t)
      held = free8()
      s.bri = int32 j["bri"].getInt
      for g in j["seg"]: (s.fx = int32 g["fx"].getInt; s.sx = int32 g["sx"].getInt)
      true
    except CatchableError: false
elif lib == "jsony":
  import jsony
  type
    Sg = object
      fx, sx: int32
    Dto = object
      bri: int32
      seg: seq[Sg]
  proc parse(t: string): bool =
    try:
      let j = t.fromJson(Dto)
      held = free8()
      s.bri = j.bri
      for g in j.seg: (s.fx = g.fx; s.sx = g.sx)
      true
    except CatchableError: false
elif lib == "cjson":
  type J {.importc: "cJSON", header: "cJSON.h", incompleteStruct.} = object
    next, child: ptr J
    valueint: cint
  proc pr(t: cstring): ptr J {.importc: "cJSON_Parse", header: "cJSON.h".}
  proc get(j: ptr J, k: cstring): ptr J {.importc: "cJSON_GetObjectItem", header: "cJSON.h".}
  proc del(j: ptr J) {.importc: "cJSON_Delete", header: "cJSON.h".}
  proc parse(t: string): bool =
    let j = pr(cstring t)
    if j == nil: return false
    held = free8()
    s.bri = get(j, "bri").valueint
    var g = get(j, "seg").child
    while g != nil: (s.fx = get(g, "fx").valueint; s.sx = get(g, "sx").valueint; g = g.next)
    del(j)
    true
elif lib == "ajson":
  proc aj_parse(t: cstring, n: csize_t, bri, fx, sx: ptr int32, held: ptr cint): bool {.importc, cdecl.}
  proc parse(t: string): bool = aj_parse(cstring t, csize_t t.len, addr s.bri, addr s.fx, addr s.sx, addr held)
elif lib == "pull":
  import pull
  proc parse(t: string): bool {.raises: [].} =
    var r: Reader
    fields(t, r, k):
      if same(t, k, "bri"): s.bri = num(t, r)
      elif same(t, k, "seg"):
        items(t, r):
          fields(t, r, k2):
            if same(t, k2, "fx"): s.fx = num(t, r)
            elif same(t, k2, "sx"): s.sx = num(t, r)
            else: discard skip(t, r)
      else: discard skip(t, r)
    held = free8()
    done(t, r)
else:
  proc parse(t: string): bool = t.len > 0
when lib == "pull":
  type S = Str[32]
else:
  type S = string
type
  Seg = object
    id, start, stop, len, grp, spc, `of`: int32
    on, frz: bool
    bri, cct, `set`, lc: int32
    n: S
    col: array[3, array[3, int32]]
    fx, sx, ix, pal, c1, c2, c3: int32
    sel, rev, mi: bool
  State = object
    on: bool
    bri, transition: int32
    seg: array[2, Seg]
var held2: cint
var big: array[2048, char]
when lib == "pull":
  proc toS(x: string): S = (for c in x: (result.d[result.n] = c; inc result.n))
  proc emitJ(v: State): int =
    var w: Writer
    write(big, w, v)
    held2 = free8()
    w.n
else:
  proc toS(x: string): S = x
  when lib == "jsony":
    proc emitJ(v: State): int =
      let t = v.toJson()
      held2 = free8()
      copyMem(addr big[0], addr t[0], t.len)
      t.len
  elif lib == "ajson":
    proc aj_begin() {.importc, cdecl.}
    proc aj_root(on: bool, bri, tr: int32) {.importc, cdecl.}
    proc aj_seg(v: ptr int32, b: ptr bool, n: cstring) {.importc, cdecl.}
    proc aj_end(o: ptr char, n: cint): cint {.importc, cdecl.}
    proc emitJ(v: State): int =
      aj_begin()
      aj_root(v.on, v.bri, v.transition)
      for g in v.seg:
        var i = [g.id, g.start, g.stop, g.len, g.grp, g.spc, g.`of`, g.bri, g.cct, g.`set`, g.lc, g.fx, g.sx, g.ix, g.pal, g.c1, g.c2, g.c3, g.col[0][0], g.col[0][1], g.col[0][2], g.col[1][0], g.col[1][1], g.col[1][2], g.col[2][0], g.col[2][1], g.col[2][2]]
        var b = [g.on, g.frz, g.sel, g.rev, g.mi]
        aj_seg(addr i[0], addr b[0], cstring g.n)
      held2 = free8()
      aj_end(addr big[0], cint big.len)
  else:
    proc emitJ(v: State): int = v.bri.int
proc NimMain() {.importc, cdecl.}
proc app_main() {.exportc, cdecl.} =
  NimMain()
  var t = text
  discard parse(t)
  let f0 = free8()
  let c = cycles()
  var ok = true
  for i in 0 ..< 20: ok = ok and parse(t)
  let d = (cycles() - c) div 20
  let used = f0 - held
  printf("JSON %d bytes ok %d bri %d fx %d sx %d cycles %u heap held %d leaked %d\n", cint t.len, cint ok, s.bri, s.fx, s.sx, d, used, f0 - free8())
  var v = State(on: true, bri: 128, transition: 7)
  for i, g in v.seg.mpairs:
    g = Seg(id: int32 i, stop: 300, len: 300, grp: 1, on: true, bri: 255, cct: 127, lc: 1, n: toS("Tree \"top\""), sx: 128, ix: 128, c1: 128, c2: 128, c3: 16, sel: true)
    g.col[0] = [255'i32, 160, 0]
  var n = emitJ(v)
  let g0 = free8()
  let c2 = cycles()
  for i in 0 ..< 20: n = emitJ(v)
  let d2 = (cycles() - c2) div 20
  var sum = 0'u32
  for i in 0 ..< n: sum = sum * 31 + uint32(ord big[i])
  printf("JSON write %d bytes sum %u cycles %u heap held %d\n", cint n, sum, d2, g0 - held2)
  printf("%.60s ... %.40s\n", addr big[0], addr big[max(0, n - 40)])
  printf("DONE\n")
  while true: vTaskDelay(1000)
