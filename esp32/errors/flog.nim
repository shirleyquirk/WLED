## Fixed-size log records in memory that survives a reset. Writing one never
## allocates, waits or fails. A slow reader loses the oldest and can count them.
{.push raises: [], stackTrace: off.}
type
  Level* = enum lDebug, lInfo, lWarn, lError, lFatal
  Rec* = object                      # 64 bytes
    seqNo*, ms*: uint32              # seqNo 0 while being written
    code*: int32
    level*: Level
    text*: array[51, char]
const N* = 32'u32
type Ring* = object
  magic*, boots*, last*, pad: uint32
  recs*: array[N, Rec]
static: doAssert sizeof(Rec) == 64
var mem {.importc: "flog_mem", header: "ring.h".}: array[516, uint32]
template ring*: var Ring = cast[ptr Ring](addr mem[0])[]
var next: uint32                     # in normal RAM: RTC memory has no atomics
proc now(): uint32 {.importc: "esp_log_timestamp", header: "esp_log.h".}

proc open*() =
  if ring.magic != 0x4E494D31'u32:
    zeroMem(addr mem[0], sizeof(Ring))
    ring.magic = 0x4E494D31'u32
  inc ring.boots
  next = ring.last
proc log*(level: Level, text: cstring, code: int32 = 0) =
  let s = atomicAddFetch(addr next, 1, ATOMIC_RELAXED)
  let r = addr ring.recs[s mod N]
  r.seqNo = 0
  atomicThreadFence(ATOMIC_RELEASE)
  r.ms = now(); r.code = code; r.level = level
  var i = 0
  while i < 50 and text[i] != '\0': (r.text[i] = text[i]; inc i)
  r.text[i] = '\0'
  atomicThreadFence(ATOMIC_RELEASE)
  r.seqNo = s
  ring.last = s
proc read*(s: uint32, r: var Rec): bool =
  ## False if the record is gone or half-written.
  r = ring.recs[s mod N]
  atomicThreadFence(ATOMIC_ACQUIRE)
  r.seqNo == s and ring.recs[s mod N].seqNo == s
proc newest*(): uint32 = atomicLoadN(addr next, ATOMIC_ACQUIRE)
{.pop.}
