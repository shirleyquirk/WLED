## The rig's program.
##   rig key                     makes an access key; prints it once, with its hash
##   rig serve [settings]        MCP over HTTP, for Claude in the cloud
##   rig stdio [settings]        MCP on stdin and stdout, for Claude Code on this computer
##   rig call TOOL [JSON]        runs one action by hand; RIG_CONFIG names the settings
import std/[asyncdispatch, asynchttpserver, json, os, strutils, sysrand]
import actions, config, mcp

const defaultConfig = "/etc/rig.json"

func sameText(a, b: string): bool =
  ## Takes the same time wherever the texts differ.
  if a.len != b.len: return false
  var d = 0
  for i in 0 ..< a.len: d = d or (ord(a[i]) xor ord(b[i]))
  d == 0

proc allowed(rig: Rig; req: Request): bool =
  let h = $req.headers.getOrDefault("authorization")
  h.len > 7 and cmpIgnoreCase(h[0 .. 6], "bearer ") == 0 and
    sameText(sha256Hex(h[7 .. ^1]), rig.cfg.keySha256)

proc answer(rig: Rig; req: Request) {.async.} =
  const jsonType = {"content-type": "application/json", "cache-control": "no-store"}
  # The key comes first, so a stranger learns nothing else about the server.
  if not rig.allowed(req):
    await req.respond(Http401, "", newHttpHeaders({"www-authenticate": "Bearer"}))
  elif req.url.path != "/mcp": await req.respond(Http404, "")
  elif req.headers.hasKey("origin") and
      $req.headers["origin"] notin ["https://claude.ai", "https://claude.com"]:
    await req.respond(Http403, "")
  elif req.reqMethod != HttpPost: await req.respond(Http405, "", newHttpHeaders({"allow": "POST"}))
  else:
    let r = await rig.handle(req.body)
    if r.body.isNil: await req.respond(Http202, "")
    else: await req.respond(if r.badRequest: Http400 else: Http200, $r.body, newHttpHeaders(jsonType))

proc serve(rig: Rig) {.async.} =
  if rig.cfg.keySha256.len != 64: quit "keySha256 is missing from the settings. Run: rig key"
  let server = newAsyncHttpServer(maxBody = 65536, readTimeout = 10_000)
  server.listen(Port(rig.cfg.port), rig.cfg.address)
  echo "listening on ", rig.cfg.address, ":", rig.cfg.port
  while true:
    if server.shouldAcceptRequest(): 
      await server.acceptRequest(proc (req: Request) {.async, gcsafe.} =
        {.cast(gcsafe).}: await rig.answer(req))
    else: await sleepAsync(200)

proc stdio(rig: Rig) =
  for line in stdin.lines:
    if line.len == 0: continue
    let r = waitFor rig.handle(line)
    if not r.body.isNil:
      echo $r.body
      flushFile stdout

proc makeKey() =
  let bytes = urandom(32)
  var key = ""
  for b in bytes: key.add b.toHex.toLowerAscii
  echo "key (put it in Claude's connector settings, it is not shown again):\n  ", key
  echo "for the settings file:\n  \"keySha256\": \"", sha256Hex(key), "\""

when isMainModule:
  let args = commandLineParams()
  proc rig(at: int): Rig =
    Rig(cfg: loadConfig(if args.len > at: args[at] else: getEnv("RIG_CONFIG", defaultConfig)))
  case (if args.len > 0: args[0] else: "")
  of "key": makeKey()
  of "serve": waitFor rig(1).serve()
  of "stdio": rig(1).stdio()
  of "call":
    if args.len < 2: quit "which action?"
    try: echo pretty(waitFor rig(99).callTool(args[1], if args.len > 2: parseJson(args[2]) else: newJObject()))
    except CatchableError as e: quit e.msg.splitLines[0]
  else: quit "usage: rig key | serve [settings] | stdio [settings] | call TOOL [JSON]"
