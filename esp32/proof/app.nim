## Proof firmware: HTTP JSON API, DDP receive and one ported effect, on ESP-IDF only.
import std/json
import guard, idf, fxmath, pacifica

const N = 300
type Mode = enum mSolid, mPacifica, mLive
var
  px: array[N, Rgb]              # shared between tasks: plain values, no refs
  mode = mPacifica
  solid = Rgb(r: 1, g: 2, b: 3)
  liveUntil: int64
  frames: uint32

proc cppPacifica(o: ptr Rgb, n: cuint, now: uint32, sp, it: uint8, a0, a1: ptr uint16, st: ptr uint32) {.importc: "cpp_pacifica", cdecl.}
proc check(e: EspErr, what: string) =
  if e != 0: echo "FAILED ", what, " ", e

proc reply(r: ptr HttpdReq, j: JsonNode): EspErr =
  let s = $j
  discard httpd_resp_set_type(r, "application/json")
  httpd_resp_send(r, s.cstring, s.len)

proc getInfo(r: ptr HttpdReq): EspErr {.cdecl.} =
  reply(r, %*{"ver": "nim-proof", "leds": {"count": N}, "live": mode == mLive, "frames": frames, "freeheap": esp_get_free_heap_size()})

proc getPixels(r: ptr HttpdReq): EspErr {.cdecl.} =
  var a = newJArray()
  for p in px: a.add %(p.r.int shl 16 or p.g.int shl 8 or p.b.int)
  reply(r, a)

proc postState(r: ptr HttpdReq): EspErr {.cdecl.} =
  if r.content_len > 2048: return httpd_resp_send_err(r, HTTPD_413_CONTENT_TOO_LARGE, "too long")
  var body = newString(int r.content_len)
  var got = 0
  while got < body.len:
    let n = httpd_req_recv(r, addr body[got], csize_t(body.len - got))
    if n <= 0: return -1
    got += n
  try:
    let j = parseJson(body)
    if j.hasKey("col"):
      let c = j["col"]
      solid = Rgb(r: uint8(c[0].getInt and 255), g: uint8(c[1].getInt and 255), b: uint8(c[2].getInt and 255))
      mode = mSolid
    if j{"fx"}.getStr == "pacifica": mode = mPacifica
    result = reply(r, %*{"success": true})
  except CatchableError:
    result = httpd_resp_send_err(r, HTTPD_400_BAD_REQUEST, "bad json")

proc ddpTask(p: pointer) {.cdecl.} =
  let s = socket(2, 2, 0)
  var sa = SockAddrIn(sin_family: 2, sin_port: htons(4048))
  check bindSock(s, addr sa, cint sizeof(sa)), "bind"
  var b: array[1500, uint8]
  while true:
    let n = recvBuf(s, addr b[0], csize_t sizeof(b), 0)
    if n < 10 or (b[0] and 0xC0) != 0x40: continue
    let off = (int(b[6]) shl 8 or int(b[7])) div 3
    for i in 0 ..< min((n - 10) div 3, N - off):
      px[off + i] = Rgb(r: b[10 + i*3], g: b[11 + i*3], b: b[12 + i*3])
    liveUntil = esp_timer_get_time() + 2_500_000
    mode = mLive

proc bench() =
  var s: Pacifica
  var a0, a1: uint16
  var st: uint32
  var a, b {.global.}: array[N, Rgb]
  var cn, cc: uint32
  var same = true
  for f in 0'u32 ..< 20:
    var t = cycles()
    s.render(a, f * 23, 128, 128)
    cn += cycles() - t
    t = cycles()
    cppPacifica(addr b[0], N, f * 23, 128, 128, addr a0, addr a1, addr st)
    cc += cycles() - t
    same = same and a == b
  echo "BENCH nim=", cn div 20, " cpp=", cc div 20, " identical=", same

proc run() =
  echo "heap at start ", esp_get_free_heap_size()
  bench()
  check nvs_flash_init(), "nvs"
  check esp_netif_init(), "netif"
  check esp_event_loop_create_default(), "events"
  check example_connect(), "connect"
  var cfg = defaultHttpd()
  cfg.stack_size = 8192
  var h: HttpdHandle
  check httpd_start(addr h, addr cfg), "httpd"
  var uris = [HttpdUri(uri: "/json/info", `method`: HTTP_GET, handler: getInfo),
              HttpdUri(uri: "/json/live", `method`: HTTP_GET, handler: getPixels),
              HttpdUri(uri: "/json/state", `method`: HTTP_POST, handler: postState)]
  for u in uris.mitems: check httpd_register_uri_handler(h, addr u), "uri"
  discard startTask(ddpTask, "ddp", 6144, nil, 5, nil)
  echo "READY heap ", esp_get_free_heap_size()
  var fx: Pacifica
  while true:
    let us = esp_timer_get_time()
    if mode == mLive and us > liveUntil: mode = mSolid
    case mode
    of mPacifica: fx.render(px, uint32(us div 1000), 128, 128)
    of mSolid: (for p in px.mitems: p = solid)
    of mLive: discard
    inc frames
    vTaskDelay(2)

proc NimMain() {.importc, cdecl.}
proc app_main() {.exportc, cdecl.} =
  NimMain()
  run()
