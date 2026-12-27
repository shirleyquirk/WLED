## The rig: an MCP server for test boards, on a Pico W. It connects out to the
## relay (../../relay) and listens on nothing.
##
## Everything runs in one loop. A job that has to wait calls rest(), which keeps
## the link to the relay alive and answers other requests meanwhile.
import hal, loader, text, ws28
import pull except Text
{.push raises: [].}

const
  buildHost = "github.com"
  buildPath = "/shirleyquirk/WLED/releases/download/"
  toolList = block:
    var s = ""
    for c in staticRead("tools.json"):
      if c != '\n': s.add c
    s
  versions = ["2025-11-25", "2025-06-18", "2025-03-26"]
  modernVersionKey = "io.modelcontextprotocol/protocolVersion"
  maxRequest = 9000           ## the relay sends at most 8 KB and a short first line
  maxLog = 8000
  maxPulses = 7300            ## 300 lights are 7200 pulses
  boards = 5

type
  Args = object               ## the arguments of every tool
    board, seconds, input, milliseconds, show: int32
    build, until: Str[101]    ## one longer than allowed, to notice a cut
    sha256, part: Str[65]
    send: Str[501]
    reset: bool
  Tool = enum
    listBoards, flash, serial, captureLeds
  Job = object
    waiting, running: bool
    tool: Tool
    args: Args
    number: int32             ## the relay's number for the request
    id: Text[80]              ## the request's own id, just as it came
  LinkState = enum
    away, opening, greeting, up
  Asking = enum
    command, wifiName, wifiPassword

const toolNames = [listBoards: "list_boards", flash: "flash", serial: "serial", captureLeds: "capture_leds"]

var
  settings: Settings
  job: Job
  outbox: Text[40_000]        ## one message to the relay
  inbox, message: array[maxRequest + 16, char]
  inboxLen, messageLen: int
  link: LinkState
  linkAt, heardAt, pingAt, retryAt: uint32
  retryAfter = 1000'u32
  scratch {.align: 4.}: array[maxPulses, uint32]   ## capture words, a log, or a piece of a build
  problem: Text[200]          ## why something failed
  header: Text[2000]          ## one line of GitHub's answer
  fileHost: Text[80]          ## where GitHub keeps the build, ending in a zero byte
  filePath: Text[2000]
  asking: Asking
  line: Text[130]

proc rest(ms: uint32)

func since(t: uint32): uint32 {.inline.} = {.cast(noSideEffect).}: hal_ms() - t
template bytes(): untyped = cast[ptr UncheckedArray[byte]](scratch[0].addr)
func view(s: Str): Text[s.N] = (result.add toOpenArray(s.d, 0, s.n - 1))

proc no(why: string): bool =
  problem.clear()
  problem.add why
  false

# --- the link to the relay -----------------------------------------------------

proc say(s: openArray[char]) =
  if s.len > 0: hal_console_write(s[0].unsafeAddr, s.len.cint)

proc drop(why: string) =
  if link != away: (say "relay: "; say why; say "\r\n")
  hal_net_close(0)
  link = away
  inboxLen = 0
  messageLen = 0
  retryAt = hal_ms() + retryAfter
  retryAfter = min(retryAfter * 2, 60_000)

proc writeAll(slot: cint; p: pointer; n: int): bool =
  var
    at = 0
    moved = hal_ms()
  while at < n:
    let took = hal_net_write(slot, cast[pointer](cast[uint](p) + at.uint), cint(n - at))
    if took > 0: (at += took; moved = hal_ms())
    elif hal_net_state(slot) != NET_OPEN or since(moved) > 10_000: return false
    else: hal_poll()
  true

proc sendFrame(op: byte; data: openArray[char]) =
  ## One WebSocket message. A client has to mask what it sends.
  var
    head: array[8, byte]
    n = 4
    mask: array[4, byte]
    piece: array[256, byte]
  hal_random(mask[0].addr, 4)
  head[0] = 0x80 or op
  if data.len < 126: (head[1] = byte(0x80 or data.len); n = 2)
  else: (head[1] = 0x80 or 126; head[2] = byte(data.len shr 8); head[3] = byte(data.len and 255))
  for i in 0 ..< 4: head[n + i] = mask[i]
  if not writeAll(0, head[0].addr, n + 4): (drop "lost"; return)
  var at = 0
  while at < data.len:
    let k = min(piece.len, data.len - at)
    for i in 0 ..< k: piece[i] = byte(data[at + i]) xor mask[(at + i) and 3]
    if not writeAll(0, piece[0].addr, k): (drop "lost"; return)
    at += k

proc sha256Hex(s: openArray[char]): Text[64] =
  var
    h: Hash
    d: array[32, byte]
  hal_hash_start(h.addr, false)
  if s.len > 0: hal_hash_add(h.addr, s[0].unsafeAddr, s.len.cint)
  hal_hash_end(h.addr, d[0].addr)
  result.addHex d

proc begin(number: int32; status: int) =
  outbox.clear()
  outbox.add "{\"n\":"
  outbox.add number
  outbox.add ",\"status\":"
  outbox.add status
  outbox.add "}\n"

proc begin(number: int32; status: int; id: openArray[char]; what: string) =
  begin(number, status)
  outbox.add "{\"jsonrpc\":\"2.0\",\"id\":"
  outbox.add id
  outbox.add ",\""
  outbox.add what
  outbox.add "\":"

proc send() = sendFrame(1, outbox.view)

proc refuse(number: int32; status: int; id: openArray[char]; code: int; why: string) =
  begin(number, status, id, "error")
  outbox.add "{\"code\":"
  outbox.add code
  outbox.add ",\"message\":\""
  outbox.add why
  outbox.add "\"}}"
  send()

proc beginResult(number: int32; id: openArray[char]) =
  ## A tool's answer: JSON text, or a plain sentence, inside a JSON string.
  begin(number, 200, id, "result")
  outbox.add "{\"content\":[{\"type\":\"text\",\"text\":\""
  outbox.esc = 1

proc endResult(failed: bool) =
  outbox.esc = 0
  outbox.add "\"}],\"isError\":"
  outbox.add failed
  outbox.add "}}"
  send()

# --- requests ------------------------------------------------------------------

func peek(t: openArray[char]; r: Reader): char =
  var i = r.at
  while i < t.len and t[i] in {' ', '\t', '\r', '\n'}: inc i
  if i < t.len: t[i] else: '\0'

proc readArgs(t: openArray[char]; tool: Tool; a: var Args): bool =
  ## Reads only the arguments that this tool has, of the right type.
  const has = [
    listBoards: @[], flash: @["board", "build", "sha256", "part"],
    serial: @["board", "seconds", "reset", "send", "until"], captureLeds: @["input", "milliseconds", "show"]]
  a = Args(board: -1, seconds: 5, milliseconds: 200, show: 10)
  var
    r: Reader
    wrong = false
  if t.len > 0:
    fields(t, r, k):
      var known = false
      template take(name: static string; f: untyped) =
        if not known and same(t, k, name):
          const inTool = block:
            var s: set[Tool]
            for x in Tool:
              for n in has[x]:
                if n == name: s.incl x
            s
          if tool in inTool:
            known = true
            let c = peek(t, r)
            when f is int32: (if c notin {'0' .. '9', '-'}: wrong = true)
            elif f is bool: (if c notin {'t', 'f'}: wrong = true)
            else: (if c != '"': wrong = true)
            read(t, r, f)
      take("board", a.board); take("seconds", a.seconds); take("milliseconds", a.milliseconds)
      take("input", a.input); take("show", a.show); take("build", a.build); take("until", a.until)
      take("sha256", a.sha256); take("part", a.part); take("send", a.send); take("reset", a.reset)
      if not known: (wrong = true; discard skip(t, r))
    if not done(t, r): wrong = true
  if wrong: return no "an argument is unknown or of the wrong type"
  if tool in {flash, serial} and a.board notin 0'i32 ..< boards.int32: return no "board must be 0 to 4"
  case tool
  of listBoards: discard
  of flash:
    let name = a.build.view
    # TAG/FILE, and neither starts with a dot, so there is no way up and out
    var slashes = 0
    for i in 0 ..< name.n:
      let first = i == 0 or name.d[i - 1] == '/'
      if name.d[i] == '/' and not first: inc slashes
      elif name.d[i] notin {'a' .. 'z', 'A' .. 'Z', '0' .. '9'} and (first or name.d[i] notin {'.', '_', '-'}):
        return no "bad build name"
    if slashes != 1 or name.n > 100 or name.d[name.n - 1] == '/': return no "bad build name"
    if a.sha256.n != 64: return no "sha256 must be 64 hex digits"
    if not (equal(a.part.view.view, "app") or equal(a.part.view.view, "full")): return no "part must be app or full"
  of serial:
    if a.seconds notin 1'i32 .. 60'i32: return no "seconds must be 1 to 60"
    if a.send.n > 500 or a.until.n > 100: return no "send or until is too long"
  of captureLeds:
    if a.milliseconds notin 10'i32 .. 2000'i32: return no "milliseconds must be 10 to 2000"
    if a.input notin 0'i32 .. 2'i32: return no "input must be 0 to 2"
    if a.show notin 0'i32 .. 300'i32: return no "show must be 0 to 300"
  true

proc showBoards(number: int32; id: openArray[char]) =
  beginResult(number, id)
  outbox.add "{\"boards\":["
  for i in 0 ..< boards:
    if i > 0: outbox.add ','
    outbox.add "{\"board\":"
    outbox.add i
    outbox.add ",\"powered\":"
    outbox.add hal_powered(i.cint)
    outbox.add '}'
  outbox.add "],\"busy\":\""
  if job.running or job.waiting: outbox.add toolNames[job.tool]
  outbox.add "\"}"
  endResult(false)

proc onRequest(number: int32; t: openArray[char]) =
  template part(s: Span): untyped = toOpenArray(t, s.a, s.b - 1)
  var
    r: Reader
    name, id, params: Span
  if peek(t, r) != '{': (refuse(number, 400, "null", -32600, "not a request"); return)
  fields(t, r, k):
    if same(t, k, "method") and peek(t, r) == '"': name = str(t, r)
    elif same(t, k, "id"): id = skip(t, r)
    elif same(t, k, "params"): params = skip(t, r)
    else: discard skip(t, r)
  if not done(t, r): (refuse(number, 400, "null", -32700, "not JSON"); return)
  if name.b == name.a: (refuse(number, 400, "null", -32600, "not a request"); return)
  if id.b == id.a: (begin(number, 202); send(); return)       # a notification
  if id.b - id.a > 80 or t[id.a] notin {'"', '-', '0' .. '9'}:
    refuse(number, 400, "null", -32600, "bad id"); return
  var tool, args, version: Span
  var modern = false
  if params.b > params.a and t[params.a] == '{':
    var p = Reader(at: params.a)
    fields(t, p, k):
      if same(t, k, "name") and peek(t, p) == '"': tool = str(t, p)
      elif same(t, k, "protocolVersion") and peek(t, p) == '"': version = str(t, p)
      elif same(t, k, "arguments"): args = skip(t, p)
      elif same(t, k, "_meta") and peek(t, p) == '{':
        fields(t, p, m):
          if same(t, m, modernVersionKey): modern = true
          discard skip(t, p)
      else: discard skip(t, p)
  # 2026-07-28 and later have no handshake. This tells such a client to fall
  # back to one.
  if modern: (refuse(number, 400, part(id), -32600, "this server needs initialize first"); return)
  if same(t, name, "initialize"):
    begin(number, 200, part(id), "result")
    outbox.add "{\"protocolVersion\":\""
    var found = 0
    for i, v in versions:
      if equal(part(version), v): found = i
    outbox.add versions[found]
    outbox.add "\",\"capabilities\":{\"tools\":{}},\"serverInfo\":{\"name\":\"rig\",\"title\":\"LED test rig\",\"version\":\"0.2.0\"}}}"
    send()
  elif same(t, name, "ping"):
    begin(number, 200, part(id), "result")
    outbox.add "{}}"
    send()
  elif same(t, name, "tools/list"):
    begin(number, 200, part(id), "result")
    outbox.add toolList
    outbox.add '}'
    send()
  elif same(t, name, "tools/call"):
    for which in Tool:
      if equal(part(tool), toolNames[which]):
        var a {.global.}: Args
        if not readArgs(part(args), which, a): discard
        elif which == listBoards: (showBoards(number, part(id)); return)
        elif job.running or job.waiting: discard no "the rig is busy"
        else:
          job.args = a
          job.tool = which
          job.number = number
          job.id.clear()
          job.id.add part(id)
          job.waiting = true
          return
        beginResult(number, part(id))
        outbox.add problem.view
        endResult(true)
        return
    refuse(number, 200, part(id), -32602, "unknown tool")
  else: refuse(number, 200, part(id), -32601, "unknown method")

proc onMessage(t: openArray[char]) =
  ## A first line {"n":number,"key":"..."}, then the request as Claude sent it.
  let cut = find(t, "\n")
  if cut < 0: (drop "bad message"; return)
  var
    r: Reader
    number = 0'i32
    key: Str[129]
  template first(): untyped = toOpenArray(t, 0, cut - 1)
  fields(first, r, k):
    if same(first, k, "n"): number = num(first, r)
    elif same(first, k, "key"): read(first, r, key)
    else: discard skip(first, r)
  if not done(first, r): (drop "bad message"; return)
  # The relay has checked the key already. Checking it here too means that
  # getting hold of the relay isn't enough.
  if not equal(sha256Hex(key.view.view).view, settings.claude_hash.cview):
    begin(number, 401)
    send()
  else: onRequest(number, toOpenArray(t, cut + 1, t.len - 1))

proc takeFrames() =
  while link == up and inboxLen >= 2:
    var
      n = ord(inbox[1])
      at = 2
    if n == 126:
      if inboxLen < 4: return
      n = ord(inbox[2]) shl 8 or ord(inbox[3])
      at = 4
    elif n > 126: (drop "message too long"; return)            # or masked, which is wrong too
    if n + messageLen > maxRequest: (drop "message too long"; return)
    if inboxLen < at + n: return
    let
      op = ord(inbox[0]) and 15
      final = (ord(inbox[0]) and 0x80) != 0
    if op <= 1:
      for i in 0 ..< n: message[messageLen + i] = inbox[at + i]
      messageLen += n
    var ping: Text[125]
    if op == 9: ping.add toOpenArray(inbox, at, at + min(n, 125) - 1)
    inboxLen -= at + n
    if inboxLen > 0: moveMem(inbox[0].addr, inbox[at + n].addr, inboxLen)
    case op
    of 0, 1:
      if final:
        let len = messageLen
        messageLen = 0
        onMessage(toOpenArray(message, 0, len - 1))
    of 8: (drop "closed by the relay"; return)
    of 9: sendFrame(10, ping.view)
    of 10: discard
    else: (drop "unexpected frame"; return)

proc keepLink() =
  if link == away:
    if settings.relay[0] == '\0' or settings.rig_key[0] == '\0' or not hal_wifi_up(): return
    if cast[int32](hal_ms() - retryAt) < 0: return
    hal_net_open(0, cast[cstring](settings.relay[0].addr))
    link = opening
    linkAt = hal_ms()
    return
  if hal_net_state(0) == NET_CLOSED: (drop "no connection"; return)
  if link == opening:
    if hal_net_state(0) == NET_OPEN:
      var nonce: array[18, byte]
      hal_random(nonce[0].addr, 18)
      outbox.clear()
      outbox.add "GET /rig HTTP/1.1\r\nHost: "
      outbox.add settings.relay.cview
      outbox.add "\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Version: 13\r\nSec-WebSocket-Key: "
      # Any 16 random bytes in base64. The certificate already proves who
      # answers, so the reply's hash of this isn't checked.
      const letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
      for i in 0 ..< 21: outbox.add letters[int(nonce[i mod 18] + uint8(i)) and 63]
      outbox.add "A==\r\nAuthorization: Bearer "
      outbox.add settings.rig_key.cview
      outbox.add "\r\n\r\n"
      if writeAll(0, outbox.d[0].addr, outbox.n): link = greeting else: drop "lost"
    elif since(linkAt) > 30_000: drop "no answer"
    return
  let n = hal_net_read(0, inbox[inboxLen].addr, cint(inbox.len - inboxLen))
  if n > 0: (inboxLen += n; heardAt = hal_ms())
  if link == greeting:
    let ends = find(toOpenArray(inbox, 0, inboxLen - 1), "\r\n\r\n")
    if ends < 0:
      if since(linkAt) > 30_000 or inboxLen == inbox.len: drop "no answer"
      return
    if not equal(toOpenArray(inbox, 0, 11), "HTTP/1.1 101"):
      drop(if equal(toOpenArray(inbox, 9, 11), "401"): "refused our key" else: "said no")
      return
    inboxLen -= ends + 4
    if inboxLen > 0: moveMem(inbox[0].addr, inbox[ends + 4].addr, inboxLen)
    link = up
    retryAfter = 1000
    heardAt = hal_ms()
    pingAt = heardAt
    say "relay: connected\r\n"
  takeFrames()
  if link == up:
    if since(pingAt) > 30_000: (pingAt = hal_ms(); sendFrame(9, ""))
    if since(heardAt) > 75_000: drop "went quiet"

# --- setting up, over USB ------------------------------------------------------

proc keep(to: var openArray[char]; s: openArray[char]) =
  for i in 0 ..< to.len: to[i] = if i < s.len and i < to.len - 1: s[i] else: '\0'

proc newKey(): Text[64] =
  var b: array[32, byte]
  hal_random(b[0].addr, 32)
  result.addHex b

proc onLine(t: openArray[char]) =
  case asking
  of wifiName:
    if t.len notin 1 .. 32: (say "1 to 32 characters. WiFi name: "; return)
    keep(settings.wifi_name, t)
    say "WiFi password (not shown): "
    asking = wifiPassword
    return
  of wifiPassword:
    asking = command
    if t.len != 0 and t.len notin 8 .. 63: say "A WiFi password has 8 to 63 characters. Start again with: wifi\r\n"
    else:
      keep(settings.wifi_password, t)
      hal_save(settings.addr)
      say "Saved.\r\n"
  of command:
    if equal(t, "keys"):
      let (claude, rig) = (newKey(), newKey())
      keep(settings.claude_hash, sha256Hex(claude.view).view)
      keep(settings.rig_key, rig.view)
      hal_save(settings.addr)
      say "Claude's key. Put it in Claude's connector settings and your password manager.\r\nIt is not shown again:\r\n  "
      say claude.view
      say "\r\nFor the relay's settings. These are hashes and open nothing:\r\n  CLAUDE_KEY_SHA256="
      say settings.claude_hash.cview
      say "\r\n  RIG_KEY_SHA256="
      say sha256Hex(rig.view).view
      say "\r\n"
      if link != away: drop "new keys"
    elif equal(t, "wifi"):
      say "WiFi name: "
      asking = wifiName
      return
    elif t.len > 6 and equal(toOpenArray(t, 0, 5), "relay "):
      var ok = t.len - 6 <= 120
      for i in 6 ..< t.len:
        if t[i] notin {'a' .. 'z', '0' .. '9', '.', '-'}: ok = false
      if not ok: say "Give only the name, such as: relay rig.example.workers.dev\r\n"
      else:
        keep(settings.relay, toOpenArray(t, 6, t.len - 1))
        hal_save(settings.addr)
        say "Saved.\r\n"
        if link != away: drop "new address"
        retryAfter = 1000
        retryAt = hal_ms()
    elif equal(t, "status"):
      say "WiFi "
      say(if settings.wifi_name[0] == '\0': "not set" elif hal_wifi_up(): "connected" else: "not connected")
      say ", keys "
      say(if settings.rig_key[0] == '\0': "not made" else: "made")
      say ", relay "
      say(if settings.relay[0] == '\0': "not set" elif link == up: "connected" else: "not connected")
      say "\r\n"
    elif equal(t, "restart"): hal_restart()
    elif t.len > 0:
      say "keys            make new keys, and show them once\r\n"
      say "wifi            set the WiFi name and password\r\n"
      say "relay ADDRESS   set the relay, such as rig.example.workers.dev\r\n"
      say "status          what is set and connected\r\n"
      say "restart         restart the rig\r\n"
  say "> "

proc keepConsole() =
  while true:
    let c = hal_console_read()
    if c < 0: return
    case char(c and 255)
    of '\r', '\n':
      if char(c) == '\n' and line.n == 0: continue
      say "\r\n"
      let whole = line
      line.clear()
      onLine(whole.view)
    of '\8', '\127':
      if line.n > 0:
        dec line.n
        if asking != wifiPassword: say "\8 \8"
    of ' ' .. '~':
      line.add char(c)
      if asking != wifiPassword: say [char(c)]
    else: discard

# --- jobs ----------------------------------------------------------------------

proc service() =
  hal_poll()
  keepConsole()
  keepLink()

proc rest(ms: uint32) =
  let t = hal_ms()
  while true:
    service()
    if since(t) >= ms: return

func startsWith(line, name: openArray[char]): bool =
  ## name is in small letters; header names come in either.
  if line.len < name.len: return false
  for i in 0 ..< name.len:
    if (if line[i] in 'A' .. 'Z': char(ord(line[i]) + 32) else: line[i]) != name[i]: return false
  true

proc keepAddress(url: openArray[char]): bool =
  ## GitHub sends a release's files from another host of its own, and no other will do.
  const (scheme, owner) = ("https://", ".githubusercontent.com")
  if not startsWith(url, scheme): return false
  var slash = scheme.len
  while slash < url.len and url[slash] in {'a' .. 'z', '0' .. '9', '-', '.'}: inc slash
  if slash == url.len or url[slash] != '/' or slash - scheme.len <= owner.len or
    not equal(toOpenArray(url, slash - owner.len, slash - 1), owner): return false
  fileHost.clear()
  fileHost.add toOpenArray(url, scheme.len, slash - 1)
  fileHost.add '\0'
  filePath.clear()
  for i in slash ..< url.len:
    if url[i] notin '!' .. '~': return false
    filePath.add url[i]
  not (fileHost.full or filePath.full)

proc get(host: cstring; path, name: openArray[char]; size: var uint32): int =
  ## Asks for a file and reads up to where its bytes start. Gives the HTTP status,
  ## or 0 with the problem set.
  hal_net_open(1, host)
  var t = hal_ms()
  while hal_net_state(1) == NET_OPENING:
    if since(t) > 30_000: break
    rest(1)
  template failed(why: string) =
    discard no why
    return 0
  proc send(s: openArray[char]): bool = writeAll(1, s[0].unsafeAddr, s.len)
  if hal_net_state(1) != NET_OPEN: failed "could not reach GitHub"
  if not (send("GET ") and send(path) and (name.len == 0 or send(name)) and
      send(" HTTP/1.1\r\nHost: ") and send(toOpenArray(host, 0, host.len - 1)) and
      send("\r\nUser-Agent: rig\r\nAccept-Encoding: identity\r\nConnection: close\r\n\r\n")):
    failed "lost GitHub"
  var lines = 0
  size = 0
  header.clear()
  t = hal_ms()
  while true:
    var c: char
    if hal_net_read(1, c.addr, 1) != 1:
      if hal_net_state(1) == NET_CLOSED or since(t) > 30_000: failed "lost GitHub"
      rest(1)
      continue
    if c == '\r': continue
    if c != '\n':
      header.add c
      continue
    if header.n == 0: return
    if lines == 0:
      if header.n < 12: failed "bad answer from GitHub"
      for i in 9 .. 11:
        if header.d[i] notin '0' .. '9': failed "bad answer from GitHub"
        result = result * 10 + ord(header.d[i]) - ord('0')
    const (lengthKey, locationKey) = ("content-length: ", "location: ")
    if startsWith(header.view, lengthKey):
      for i in lengthKey.len ..< header.n:
        if header.d[i] notin '0' .. '9' or size > 100_000_000: failed "bad answer from GitHub"
        size = size * 10 + uint32(ord(header.d[i]) - ord('0'))
    elif result == 302 and startsWith(header.view, locationKey):
      if header.full or not keepAddress(toOpenArray(header.d, locationKey.len, header.n - 1)):
        failed "GitHub pointed to an address I don't accept"
    header.clear()
    inc lines
    if lines > 100: failed "bad answer from GitHub"

proc openBuild(size: var uint32): bool =
  ## Opens the file that findBuild found.
  let status = get(cast[cstring](fileHost.d[0].addr), filePath.view, "", size)
  if status == 0: return false
  if status != 200: return no "GitHub did not send the build"
  if size < 0x1020 or size > 16 * 1024 * 1024: return no "the build has a strange size"
  true

proc findBuild(name: openArray[char]): bool =
  fileHost.clear()
  var size: uint32
  let status = get(buildHost, buildPath, name, size)
  hal_net_close(1)
  if status == 0: return false
  if status != 302 or fileHost.n == 0: return no "GitHub has no such build"
  true

proc readBuild(at, n: int): bool =
  ## Reads exactly n bytes of the build into scratch.
  var
    got = 0
    t = hal_ms()
  while got < n:
    let k = hal_net_read(1, bytes()[at + got].addr, cint(n - got))
    if k > 0: (got += k; t = hal_ms(); service())
    elif hal_net_state(1) == NET_CLOSED or since(t) > 30_000: return no "the download stopped"
    else: rest(1)
  true

func u16(p: ptr UncheckedArray[byte]; at: int): int = int(p[at]) or int(p[at + 1]) shl 8

proc doFlash(l: var Loader; size: var uint32): bool =
  let
    a = job.args
    whole = equal(a.part.view.view, "full")
    at = if whole: 0'u32 else: 0x10000'u32
    board = a.board.cint
    name = a.build.view
  # First time through: check the whole file before the board is touched.
  if not findBuild(name.view) or not openBuild(size): return false
  var
    sha, md: Hash
    digest: array[32, byte]
    md5: array[16, byte]
    done = 0'u32
  hal_hash_start(sha.addr, false)
  hal_hash_start(md.addr, true)
  const keepFirst = 5120                     # enough to hold both headers
  while done < size:
    let
      n = min(block0.uint32, size - done).int
      to = min(done, keepFirst).int
    if not readBuild(to, n): return false
    hal_hash_add(sha.addr, bytes()[to].addr, n.cint)
    hal_hash_add(md.addr, bytes()[to].addr, n.cint)
    done += n.uint32
  hal_net_close(1)
  hal_hash_end(sha.addr, digest[0].addr)
  hal_hash_end(md.addr, md5[0].addr)
  var hex: Text[64]
  hex.addHex digest
  if not equal(hex.view, a.sha256.view.view):
    discard no "sha256 does not match; the download is "
    problem.add hex.view
    return false
  if not l.start(board): return no "the board does not answer; check its power and wires"
  if l.chip == unknown: return no "the board has a chip I don't know"
  let h = if whole: bootAt[l.chip] else: 0
  if bytes()[h] != 0xE9: return no "the build is not an ESP32 image for that part"
  if u16(bytes(), h + 12) != imageId[l.chip]: 
    discard no "the build is for another chip; this board is an "
    problem.add chipName[l.chip]
    return false
  if not l.speedUp(board): return no "the board stopped answering"
  # Second time through: write it. The MD5 at the end compares it with the first.
  if not openBuild(size): return false
  if not l.beginWrite(at, size): return no "erasing failed; the board may need flashing again"
  done = 0
  while done < size:
    let n = min(block0.uint32, size - done).int
    if not readBuild(0, n):
      problem.add ", so the board now has half a build"
      return false
    for i in n ..< block0: bytes()[i] = 0xFF
    if not l.writeBlock(toOpenArray(bytes(), 0, block0 - 1)):
      return no "the board stopped answering, and now has half a build"
    done += n.uint32
  if not l.md5Matches(at, size, md5): return no "what was written does not match the build"
  true

proc runFlash() =
  let t = hal_ms()
  var
    l = Loader(rest: rest)
    size = 0'u32
  let ok = doFlash(l, size)
  hal_net_close(1)
  if l.chip != unknown or ok: l.finish(job.args.board.cint) else: hal_uart_close()
  hal_lines(job.args.board.cint, false, false)
  beginResult(job.number, job.id.view)
  if ok:
    outbox.add "{\"flashed\":\""
    outbox.add job.args.build.view.view
    outbox.add "\",\"board\":"
    outbox.add job.args.board
    outbox.add ",\"chip\":\""
    outbox.add chipName[l.chip]
    outbox.add "\",\"bytes\":"
    outbox.add size
    outbox.add ",\"verified\":true,\"seconds\":"
    outbox.add since(t) div 1000
    outbox.add '}'
  else: outbox.add problem.view
  endResult(not ok)

proc runSerial() =
  let
    board = job.args.board.cint
    until = job.args.until.view
  var
    n = 0
    found = false
  template log(): untyped = cast[ptr UncheckedArray[char]](scratch[0].addr)
  if job.args.reset:
    hal_lines(board, resetLow = true, bootLow = false)
    rest(100)
  hal_uart_open(board, 115200)
  hal_lines(board, false, false)
  if job.args.send.n > 0: hal_uart_write(job.args.send.d[0].addr, job.args.send.n.cint)
  let t = hal_ms()
  while n < maxLog and not found and since(t) < uint32(job.args.seconds) * 1000:
    let k = hal_uart_read(log()[n].addr, cint(min(maxLog - n, 256)))
    if k > 0:
      let start = max(0, n - until.n)
      n += k
      found = until.n > 0 and find(toOpenArray(log(), 0, n - 1), until.view, start) >= 0
    rest(1)
  hal_uart_close()
  beginResult(job.number, job.id.view)
  outbox.add "{\"text\":\""
  outbox.esc = 2
  for i in 0 ..< n:            # a board can send anything; keep text, mark the rest
    let c = log()[i]
    case c
    of '\n', '\t', ' ' .. '~': outbox.add c
    of '\r': discard
    else: outbox.add '.'
  outbox.esc = 1
  outbox.add "\",\"cut\":"
  outbox.add n == maxLog
  if until.n > 0: (outbox.add ",\"found\":"; outbox.add found)
  outbox.add '}'
  endResult(false)

proc addRange(name: string; r: Range) =
  outbox.add '"'
  outbox.add name
  outbox.add "\":["
  outbox.add r.lo
  outbox.add ','
  outbox.add r.hi
  outbox.add ']'

proc runCapture() =
  var
    d = initDecoder(hal_capture_hz())
    level: bool
    first: array[900, byte]
    firstLen, len, frames = 0
    value: byte
  hal_capture_start(job.args.input.cint, scratch[0].addr, maxPulses)
  let t = hal_ms()
  while not hal_capture_done() and since(t) < job.args.milliseconds.uint32: rest(1)
  let pulses = hal_capture_stop(level.addr).int
  beginResult(job.number, job.id.view)
  outbox.add "{\"input\":"
  outbox.add job.args.input
  outbox.add ",\"high\":"
  outbox.add level
  outbox.add ",\"pulses\":"
  outbox.add pulses
  outbox.add ",\"frames\":["
  for i in 0 ..< pulses:
    let s = d.step(scratch[i], value)
    if s.gotByte:
      if frames == 0 and len < first.len: (first[len] = value; firstLen = len + 1)
      inc len
    if s.frameEnd:
      if frames < 20:
        if frames > 0: outbox.add ','
        outbox.add "{\"bytes\":"
        outbox.add len
        outbox.add ",\"strayBits\":"
        outbox.add d.bits
        outbox.add '}'
      inc frames
      len = 0
      d.bits = 0
  outbox.add "],\"unfinished\":"
  outbox.add len > 0 or d.bits > 0
  outbox.add ",\"badPulses\":"
  outbox.add d.badPulses
  outbox.add ",\"ns\":{"
  addRange("zeroHigh", d.zeroHigh)
  outbox.add ','
  addRange("oneHigh", d.oneHigh)
  outbox.add ','
  addRange("bit", d.period)
  outbox.add "},\"first\":\""
  for i in 0 ..< min(firstLen, job.args.show * 3):
    if i > 0 and i mod 3 == 0: outbox.add ' '
    outbox.addHex [first[i]]
  outbox.add "\"}"
  endResult(false)

proc start*() {.exportc: "rig_start", cdecl.} =
  hal_load(settings.addr)

proc step*() {.exportc: "rig_step", cdecl.} =
  service()
  if job.waiting:
    job.waiting = false
    job.running = true
    case job.tool
    of flash: runFlash()
    of serial: runSerial()
    of captureLeds: runCapture()
    of listBoards: discard
    job.running = false
{.pop.}
