import idf, flog, results
proc printf(f: cstring) {.importc, header: "<stdio.h>", varargs.}
proc esp_reset_reason(): cint {.importc, header: "esp_system.h".}
proc sendto(s: cint, b: pointer, n: csize_t, f: cint, a: pointer, l: cint): int {.importc: "lwip_sendto", header: "lwip/sockets.h".}
proc inet_addr(s: cstring): uint32 {.importc: "ipaddr_addr", header: "lwip/sockets.h".}
proc heapAllocs(): cint = 
  {.emit: "multi_heap_info_t i_; heap_caps_get_info(&i_, MALLOC_CAP_8BIT); `result` = i_.allocated_blocks;".}
{.emit: "/*INCLUDESECTION*/\n#include \"esp_heap_caps.h\"\n#include \"freertos/FreeRTOS.h\"\n#include \"freertos/task.h\"".}
proc oomHook(n: csize_t, caps: uint32, fn: cstring) {.cdecl, raises: [].} = log(lFatal, "allocation failed, bytes", int32(n))
proc regOom(cb: pointer): EspErr {.importc: "heap_caps_register_failed_alloc_callback", header: "esp_heap_caps.h".}

# 1. two tasks: one raises and catches, the other only ever succeeds
var wrong, calc, caught: uint32
var stop: bool
proc thrower(i: int): int {.noinline.} =
  if (i and 1) == 0: raise newException(ValueError, "x")
  i
proc add1(i: int): int {.noinline.} =
  if i < 0: raise newException(ValueError, "never")
  result = i + 1
proc taskA(p: pointer) {.cdecl.} =
  var i = 0
  while not stop:
    try: discard thrower(i)
    except ValueError: inc caught
    i = (i + 1) and 0xFFFF
  while true: vTaskDelay(1000)
proc taskB(p: pointer) {.cdecl.} =
  while not stop:
    var x = 0
    for k in 0 ..< 10: x = add1(x)
    inc calc
    if x != 10: inc wrong
  while true: vTaskDelay(1000)

# 2. an exception that leaves through a C callback
type Cb = proc () {.cdecl.}
proc callFromC(cb: Cb) {.importc: "c_calls", cdecl.}
proc handler() {.cdecl.} = discard thrower(0)
proc afterwards(): int {.noinline.} =
  result = 1
  result = add1(add1(result))
proc second() {.cdecl.} =
  printf("2 next callback starts\n")
  let v = afterwards()
  printf("2 next callback got %d, want 3\n", cint(v))
proc callAfter() = callFromC(second)
proc leakTask(p: pointer) {.cdecl.} =
  callFromC(handler)
  callAfter()
  while true: vTaskDelay(1000)

# 3. Result
type ErrKind = enum eSocket, eParse, eRange
type Err = object
  kind: ErrKind
  code: int32
proc parseDigit(c: char): Result[int, Err] {.raises: [].} =
  if c in '0'..'9': ok(ord(c) - ord('0')) else: err(Err(kind: eParse, code: int32(ord(c))))
proc sum(s: cstring): Result[int, Err] {.raises: [].} =
  var t = 0
  for i in 0 ..< s.len: t += ?parseDigit(s[i])
  ok(t)

proc sink(p: pointer) {.cdecl.} =
  ## Sends records as they are; a failed send is only counted.
  type Dst = object
    len, fam: uint8
    port: uint16
    ip: uint32
    z: array[8, uint8]
  let s = socket(2, 2, 0)
  var d = Dst(len: 16, fam: 2, port: htons(17868), ip: inet_addr("10.0.2.2"))
  var at = 1'u32
  var failed = 0
  var r: Rec
  while true:
    let top = newest()
    if top - at >= N and top >= at: at = top - N + 1
    while at <= top:
      if read(at, r) and sendto(s, addr r, csize_t sizeof(r), 0, addr d, 16) < 0: inc failed
      inc at
    vTaskDelay(20)

proc index(a: openArray[int], i: int): int {.noinline.} = a[i]
proc crash(p: pointer) {.cdecl.} =
  log(lError, "about to index past the end")
  var a = [1, 2, 3]
  discard index(a, 3 + int(ring.boots) - int(ring.boots))
  printf("3 STILL RUNNING after bad index\n")
proc eat(p: pointer) {.cdecl.} =
  log(lError, "about to run out of memory")
  var keep: seq[seq[byte]]
  while true: keep.add newSeq[byte](20000)

proc NimMain() {.importc, cdecl.}
proc app_main() {.exportc, cdecl.} =
  NimMain()
  flog.open()
  discard regOom(cast[pointer](oomHook))
  printf("== boot %u reset reason %d\n", ring.boots, esp_reset_reason())
  var r: Rec
  if ring.boots > 1:
    for s in uint32(max(1, int(newest()) - 3)) .. newest():
      if read(s, r): printf("kept #%u level %d code %d %s\n", r.seqNo, cint(ord(r.level)), r.code, cast[cstring](addr r.text[0]))
  if ring.boots == 1:
    discard startTask(taskA, "a", 4096, nil, 1, nil)
    discard startTask(taskB, "b", 4096, nil, 1, nil)
    vTaskDelay(3000); stop = true; vTaskDelay(50)
    printf("1 rounds %u, exceptions %u, WRONG RESULTS %u\n", calc, caught, wrong)
    discard startTask(leakTask, "l", 4096, nil, 2, nil)
    vTaskDelay(200)
    let h = heapAllocs()
    var good, bad = 0
    for i in 0 ..< 2000:
      let v = sum(if (i and 1) == 0: cstring"1234" else: cstring"12x4")
      if v.isOk: good += v.value
      else: (inc bad; log(lWarn, "parse failed", v.error.code))
    printf("3 Result: good %d bad %d, heap blocks before %d after %d\n", cint good, cint bad, h, heapAllocs())
    discard nvs_flash_init(); discard esp_netif_init(); discard esp_event_loop_create_default(); discard example_connect()
    discard startTask(sink, "log", 4096, nil, 2, nil)
    vTaskDelay(100)
    for i in 0 ..< 200: (log(lInfo, "tick", int32 i); vTaskDelay(5))
    vTaskDelay(300)
    discard startTask(crash, "crash", 4096, nil, 2, nil)
  elif ring.boots == 2: discard startTask(eat, "eat", 4096, nil, 2, nil)
  else: printf("DONE\n")
  while true: vTaskDelay(1000)
