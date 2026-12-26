## The rig's program.
##   rig keys                    makes the two keys and prints them once
##   rig connect [settings]      serves Claude in the cloud, through the relay
##   rig stdio [settings]        MCP on stdin and stdout, for Claude Code on this computer
##   rig call TOOL [JSON]        runs one action by hand; RIG_CONFIG names the settings
import std/[asyncdispatch, json, os, strutils, sysrand]
import actions, config, mcp, relay

const defaultConfig = "/etc/rig.json"

proc stdio(rig: Rig) =
  for line in stdin.lines:
    if line.len == 0: continue
    let r = waitFor rig.handle(line)
    if not r.body.isNil:
      echo $r.body
      flushFile stdout

proc newKey(): string =
  for b in urandom(32): result.add b.toHex.toLowerAscii

proc makeKeys() =
  let (claude, rig) = (newKey(), newKey())
  echo "CLAUDE_KEY=", claude
  echo "RIG_KEY=", rig
  echo "CLAUDE_KEY_SHA256=", sha256Hex(claude)
  echo "RIG_KEY_SHA256=", sha256Hex(rig)

when isMainModule:
  setStdIoUnbuffered()        # so the journal shows lines as they happen
  let args = commandLineParams()
  proc rig(at: int): Rig =
    Rig(cfg: loadConfig(if args.len > at: args[at] else: getEnv("RIG_CONFIG", defaultConfig)))
  case (if args.len > 0: args[0] else: "")
  of "keys": makeKeys()
  of "connect": waitFor rig(1).connect()
  of "stdio": rig(1).stdio()
  of "call":
    if args.len < 2: quit "which action?"
    try: echo pretty(waitFor rig(99).callTool(args[1], if args.len > 2: parseJson(args[2]) else: newJObject()))
    except CatchableError as e: quit e.msg.splitLines[0]
  else: quit "usage: rig keys | connect [settings] | stdio [settings] | call TOOL [JSON]"
