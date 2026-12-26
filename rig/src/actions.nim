## Everything the rig can do. Both the command line and MCP call these, so the
## limits here hold for both. There is no way to run a command of your own.
import std/[asyncdispatch, json, math, os, osproc, posix, streams, strtabs, strutils, tables, times]
import checksums/sha2
import config, image, serialport, ws28

type
  Rig* = ref object
    cfg*: Config
    busy: string              ## the job that is running, or ""
  RigError* = object of CatchableError

const
  maxLog = 60_000             ## characters of serial output in one answer
  sampleHz = 24_000_000
  maxImage = 16 * 1024 * 1024

proc fail(msg: string) {.noreturn.} = raise newException(RigError, msg)

proc sha256Hex*(data: string): string =
  var h = initSha_256()
  h.update(data)
  $h.digest()

proc audit(rig: Rig; entry: JsonNode) =
  ## One line per job. `entry` never holds a key.
  entry["at"] = %now().utc.format("yyyy-MM-dd'T'HH:mm:ss'Z'")
  createDir rig.cfg.dir
  let f = open(rig.cfg.dir / "jobs.jsonl", fmAppend)
  defer: f.close()
  f.writeLine $entry

proc run(cmd: seq[string]; seconds: int): Future[tuple[code: int, output: string]] {.async.} =
  ## Runs a program from the settings file with no shell and an almost empty
  ## environment, and stops it when the time is up.
  var env = newStringTable({"PATH": getEnv("PATH"), "HOME": getEnv("HOME"), "LC_ALL": "C.UTF-8"})
  for k in ["https_proxy", "CURL_CA_BUNDLE"]:
    if existsEnv(k): env[k] = getEnv(k)
  let p = startProcess(cmd[0], args = cmd[1 .. ^1], env = env,
                       options = {poUsePath, poStdErrToStdOut})
  defer: p.close()
  p.inputStream.close()
  let fd = p.outputHandle.cint
  discard fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) or O_NONBLOCK)
  let deadline = epochTime() + seconds.float
  var
    buf: array[4096, char]
    ended = false
  while true:
    let n = posix.read(fd, buf[0].addr, buf.len)
    if n > 0:
      if result.output.len < maxLog:
        for i in 0 ..< n: result.output.add buf[i]
      continue
    if ended: break
    if not p.running: ended = true; continue      # one last read
    if epochTime() > deadline:
      p.kill()
      discard p.waitForExit()
      fail cmd[0].extractFilename & " took over " & $seconds & " s and was stopped"
    await sleepAsync(10)
  result.code = p.waitForExit()

func printable*(s: string): string =
  ## Serial output can hold anything. Keep text, mark the rest.
  for c in s:
    case c
    of '\n', '\t', ' ' .. '~': result.add c
    of '\r': discard
    of '\e': result.add "^["
    else: result.add '.'

func tail(s: string; n: int): string = (if s.len > n: s[^n .. ^1] else: s)

proc board(rig: Rig; name: string): Board =
  if name notin rig.cfg.boards: fail "no board called " & name.printable
  rig.cfg.boards[name]

template exclusive(rig: Rig; job: string; body: untyped) =
  ## The boards and the analyser share one USB link, so one job at a time.
  if rig.busy.len > 0: fail "the rig is busy with: " & rig.busy
  rig.busy = job
  try: body
  finally: rig.busy = ""

proc listBoards*(rig: Rig): JsonNode =
  result = %*{"boards": {}, "unusedPorts": [], "busy": rig.busy}
  var used: seq[string]
  for name, b in rig.cfg.boards:
    let there = fileExists(b.port) or symlinkExists(b.port)
    if there: used.add expandFilename(b.port)
    result["boards"][name] = %*{"chip": b.chip, "connected": there, "note": b.note}
  for p in walkPattern("/dev/serial/by-path/*"):
    if expandFilename(p) notin used: result["unusedPorts"].add %p

proc fetch(rig: Rig; build, sha256: string): Future[string] {.async.} =
  if not validName(build): fail "bad build name"
  if sha256.len != 64 or not sha256.allCharsInSet(HexDigits): fail "sha256 must be 64 hex digits"
  let
    want = sha256.toLowerAscii
    path = rig.cfg.dir / "builds" / want & ".bin"
  createDir path.parentDir
  if fileExists(path) and sha256Hex(readFile(path)) == want: return path
  if rig.cfg.buildUrl.len == 0: fail "no buildUrl in the settings"
  let (code, output) = await run(rig.cfg.curl & @["-fsSL", "--proto", "=https",
    "--proto-redir", "=https", "--max-filesize", $maxImage, "--max-time", "90",
    "-o", path & ".part", "--", rig.cfg.buildUrl & build], 100)
  if code != 0: fail "could not download " & build & ": " & output.printable.tail(300)
  let got = sha256Hex(readFile(path & ".part"))
  if got != want:
    removeFile path & ".part"
    fail "sha256 does not match: the download is " & got
  moveFile(path & ".part", path)
  return path

proc flash*(rig: Rig; boardName, build, sha256: string; part: Part): Future[JsonNode] {.async.} =
  let b = rig.board(boardName)
  rig.exclusive("flash " & boardName):
    let path = await rig.fetch(build, sha256)
    let wrong = checkImage(readFile(path), b.chip, part)
    if wrong.len > 0: fail wrong
    let start = epochTime()
    let lines = if b.autoReset: @["--before", "default_reset", "--after", "hard_reset"]
                else: @["--before", "no_reset", "--after", "no_reset"]
    # esptool itself refuses if the connected chip isn't the one named here.
    # Debian leaves out the helper program esptool usually loads, so use the
    # chip's own loader.
    let (code, output) = await run(rig.cfg.esptool & @["--chip", b.chip, "--port", b.port,
      "--no-stub", "--baud", $rig.cfg.baud] & lines & @["write_flash", "0x" & part.flashOffset.toHex(5), path], 200)
    rig.audit(%*{"job": "flash", "board": boardName, "build": build,
                 "sha256": sha256.toLowerAscii, "part": $part, "ok": code == 0})
    if code != 0: fail "esptool failed:\n" & output.printable.tail(1500)
    result = %*{"flashed": build, "board": boardName, "part": $part,
                "verified": "Hash of data verified" in output,
                "seconds": round(epochTime() - start, 1)}

proc serial*(rig: Rig; boardName: string; seconds: float; reset: bool;
             send, until: string): Future[JsonNode] {.async.} =
  if seconds notin 0.1 .. 60.0: fail "seconds must be from 0.1 to 60"
  if send.len > 2000 or until.len > 200: fail "send or until is too long"
  let b = rig.board(boardName)
  if reset and not b.autoReset: fail boardName & " has no reset circuit; press its button"
  rig.exclusive("serial " & boardName):
    let p = openSerial(b.port)
    defer: p.close()
    rig.audit(%*{"job": "serial", "board": boardName, "reset": reset, "sent": send.len})
    if reset: await p.reset()
    if send.len > 0: await p.send(send)
    let text = await p.read(seconds, until, maxLog)
    result = %*{"text": text.printable, "cut": text.len >= maxLog}
    if until.len > 0: result["found"] = %(until in text)

proc hexOf(bytes: openArray[byte]): string =
  for i, b in bytes:
    if i > 0 and i mod 3 == 0: result.add ' '
    result.add b.toHex.toLowerAscii

proc captureLeds*(rig: Rig; channels: seq[int]; milliseconds, show: int): Future[JsonNode] {.async.} =
  ## Reports bytes in the order they were on the wire, three to a light.
  if milliseconds notin 1 .. 1000: fail "milliseconds must be from 1 to 1000"
  if show notin 0 .. 300: fail "show must be from 0 to 300"
  if channels.len notin 1 .. 8: fail "name one to eight channels"
  for c in channels:
    if c notin 0 .. 7: fail "channels are 0 to 7"
  rig.exclusive("capture"):
    createDir rig.cfg.dir
    let path = rig.cfg.dir / "capture.bin"
    removeFile path
    defer: removeFile path
    let want = sampleHz div 1000 * milliseconds
    let (code, output) = await run(rig.cfg.sigrok & @["-d", "fx2lafw", "-c",
      "samplerate=" & $sampleHz, "--samples", $want, "-O", "binary", "-o", path], 30)
    if code != 0 or not fileExists(path): fail "sigrok-cli failed: " & output.printable.tail(500)
    let samples = readFile(path)
    result = %*{"milliseconds": samples.len * 1000 / sampleHz,
                "complete": samples.len >= want, "channels": {}}
    for c in channels:
      let d = decode(samples.toOpenArrayByte(0, samples.high), c, sampleHz)
      var frames = newJArray()
      for f in d.frames:
        let some = if frames.len < 5: min(f.bytes.len, show * 3) else: 0   # keep answers short
        frames.add %*{"startMs": round(f.startNs / 1_000_000, 3), "lights": f.bytes.len / 3,
                      "strayBits": f.strayBits, "sha256": sha256Hex(cast[string](f.bytes)),
                      "first": hexOf(f.bytes.toOpenArray(0, some - 1))}
      let t = d.timing
      result["channels"][$c] = %*{"frames": frames, "badPulses": d.badPulses,
        "idleHigh": d.idleHigh, "ns": {"zeroHigh": [t.t0hMin, t.t0hMax],
        "oneHigh": [t.t1hMin, t.t1hMax], "bit": [t.periodMin, t.periodMax]}}
