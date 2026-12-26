## Keeps a WebSocket open to the relay and answers what comes down it. The rig
## itself listens on nothing.
import std/[asyncdispatch, base64, json, monotimes, osproc, posix, strutils, sysrand, times, uri]
import checksums/sha1
import actions, config, mcp

const
  maxMessage = 256 * 1024
  pingEvery = 30              ## seconds; the relay's network drops quiet connections
  deadAfter = 75

type
  Link = ref object
    p: Process
    inbox: string             ## bytes read and not used yet
    outbox: string            ## bytes waiting to be sent
    accept: string            ## what the relay must answer to prove it speaks WebSocket
    heard: MonoTime
  LinkError* = object of CatchableError

proc lose(why: string) {.noreturn.} = raise newException(LinkError, why)

proc pump(l: Link) =
  ## Moves what can be moved without waiting.
  while l.outbox.len > 0:
    let n = posix.write(l.p.inputHandle.cint, l.outbox[0].addr, l.outbox.len)
    if n > 0: l.outbox = l.outbox.substr(n)
    elif errno == EAGAIN: break
    elif errno != EINTR: lose "connection lost"
  var buf: array[4096, char]
  while posix.read(l.p.errorHandle.cint, buf[0].addr, buf.len) > 0: discard
  while l.inbox.len <= maxMessage + 4096:
    let n = posix.read(l.p.outputHandle.cint, buf[0].addr, buf.len)
    if n > 0:
      l.heard = getMonoTime()
      for i in 0 ..< n: l.inbox.add buf[i]
    elif n == 0: lose "connection closed"
    elif errno == EAGAIN: break
    elif errno != EINTR: lose "connection lost"

func frame*(op: int; data: string; mask: openArray[byte]): string =
  ## One WebSocket frame from a client, which must be masked.
  result.add char(0x80 or op)
  if data.len < 126: result.add char(0x80 or data.len)
  elif data.len < 65536:
    result.add char(0x80 or 126)
    for s in [8, 0]: result.add char((data.len shr s) and 255)
  else:
    result.add char(0x80 or 127)
    for s in countdown(56, 0, 8): result.add char((data.len shr s) and 255)
  for b in mask: result.add char(b)
  for i, c in data: result.add char(byte(c) xor mask[i and 3])

type Incoming* = object
  final*: bool
  op*: int
  data*: string

func takeFrame*(inbox: var string; got: var Incoming): bool =
  ## Takes one whole frame from the front of inbox, if there is one.
  if inbox.len < 2: return false
  var
    n = ord(inbox[1])
    at = 2
  if (n and 0x80) != 0: raise newException(LinkError, "a server must not mask")
  if n >= 126:
    let more = if n == 126: 2 else: 8
    if inbox.len < 2 + more: return false
    n = 0
    for i in 0 ..< more:
      if n > maxMessage: break
      n = (n shl 8) or ord(inbox[2 + i])
    at += more
  if n > maxMessage: raise newException(LinkError, "message too long")
  if inbox.len < at + n: return false
  got = Incoming(final: (ord(inbox[0]) and 0x80) != 0, op: ord(inbox[0]) and 15,
                 data: inbox.substr(at, at + n - 1))
  inbox = inbox.substr(at + n)
  true

proc send(l: Link; op: int; data: string) = l.outbox.add frame(op, data, urandom(4))

proc answer(rig: Rig; l: Link; text: string) {.async.} =
  let j = parseJson(text)
  var status = 401
  var body = ""
  if sha256Hex(j["key"].getStr) == rig.cfg.keySha256:
    let r = await rig.handle(j["body"].getStr)
    status = if r.badRequest: 400 elif r.body.isNil: 202 else: 200
    if not r.body.isNil: body = $r.body
  l.send(1, $(%*{"n": j["n"], "status": status, "body": body}))

proc open(rig: Rig): Link =
  ## openssl makes the encrypted connection and checks the certificate, so no
  ## library has to be built into this program.
  let u = parseUri(rig.cfg.relayUrl)
  let cmd = if rig.cfg.transport.len > 0: rig.cfg.transport
            else: @["openssl", "s_client", "-quiet", "-nocommands", "-verify_quiet",
                    "-verify_return_error", "-verify_hostname", u.hostname,
                    "-servername", u.hostname, "-connect", u.hostname & ":443"]
  result = Link(p: startProcess(cmd[0], args = cmd[1 .. ^1], options = {poUsePath}),
                heard: getMonoTime())
  for fd in [result.p.inputHandle.cint, result.p.outputHandle.cint, result.p.errorHandle.cint]:
    discard fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) or O_NONBLOCK)
  let nonce = encode(urandom(16))
  result.outbox = "GET " & u.path & " HTTP/1.1\r\nHost: " & u.hostname &
    "\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13" &
    "\r\nSec-WebSocket-Key: " & nonce & "\r\nAuthorization: Bearer " & rig.cfg.relayKey & "\r\n\r\n"
  var h = newSha1State()
  h.update(nonce & "258EAFA5-E914-47DA-95CA-C5AB0DC85B11")
  result.accept = encode(h.finalize())

proc quietFor(l: Link): int64 = (getMonoTime() - l.heard).inSeconds

proc handshake(l: Link) {.async.} =
  while "\r\n\r\n" notin l.inbox:
    l.pump()
    if l.inbox.len > 16384 or l.quietFor > 20: lose "no answer from the relay"
    await sleepAsync(10)
  let head = l.inbox[0 ..< l.inbox.find("\r\n\r\n")]
  l.inbox = l.inbox.substr(head.len + 4)
  let status = head.splitWhitespace(2)
  if status.len < 2 or status[1] != "101":
    lose(if status.len > 1 and status[1] == "401": "the relay refused our key" else: "the relay said no")
  for line in head.splitLines:
    let kv = line.split(':', 1)
    if kv.len == 2 and cmpIgnoreCase(kv[0], "sec-websocket-accept") == 0 and kv[1].strip == l.accept: return
  lose "not a WebSocket server"

proc session(rig: Rig) {.async.} =
  let l = rig.open()
  defer:
    if l.p.running: l.p.kill()
    discard l.p.waitForExit()
    l.p.close()
  await l.handshake()
  echo "connected to the relay"
  var
    text = ""                 # a message can come in several frames
    pinged = getMonoTime()
    jobs: seq[Future[void]]
  while true:
    l.pump()
    var f: Incoming
    while takeFrame(l.inbox, f):
      case f.op
      of 0, 1:
        if f.op == 1: text = ""
        if text.len + f.data.len > maxMessage: lose "message too long"
        text.add f.data
        if f.final:
          if jobs.len >= 8: lose "too many requests at once"
          jobs.add rig.answer(l, text)
      of 8: lose "the relay closed the connection"
      of 9: l.send(10, f.data)
      of 10: discard
      else: lose "unexpected frame"
    for i in countdown(jobs.high, 0):
      if jobs[i].finished:
        jobs[i].read()        # raises if the job could not be answered
        jobs.del i
    if (getMonoTime() - pinged).inSeconds >= pingEvery:
      l.send(9, "")
      pinged = getMonoTime()
    if l.quietFor > deadAfter: lose "the relay went quiet"
    await sleepAsync(10)

proc connect*(rig: Rig) {.async.} =
  ## Runs for ever. Waits longer after each failure, up to a minute.
  if rig.cfg.relayUrl.len == 0 or rig.cfg.relayKey.len == 0 or rig.cfg.keySha256.len != 64:
    quit "the settings need relayUrl, relayKey and keySha256"
  posix.signal(SIGPIPE, SIG_IGN)
  var pause = 1
  while true:
    let start = getMonoTime()
    try: await rig.session()
    except CatchableError as e: echo "not connected: ", e.msg.splitLines[0]
    if (getMonoTime() - start).inSeconds > 60: pause = 1
    await sleepAsync(pause * 1000)
    pause = min(pause * 2, 60)
