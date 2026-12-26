## The rig's settings file. It lives on the rig, never in the repository.
import std/[json, os, strutils, tables]
import image

type
  Board* = object
    chip*, port*, note*: string
    autoReset*: bool          ## the board has the usual DTR/RTS reset circuit
  Config* = object
    address*: string
    port*: int
    keySha256*: string        ## of the access key; the key itself is not kept
    buildUrl*: string         ## where builds are fetched from; a file name is added
    dir*: string              ## for downloads and the job log
    esptool*, sigrok*, curl*: seq[string]
    baud*: int
    boards*: OrderedTable[string, Board]

func validName*(s: string): bool =
  ## Safe as a file name, in a URL and as a command argument.
  s.len in 1..100 and s[0] in Letters + Digits and ".." notin s and
    s.allCharsInSet(Letters + Digits + {'.', '_', '-'})

proc words(j: JsonNode; key: string; default: seq[string]): seq[string] =
  if j.hasKey(key): j[key].to(seq[string]) else: default

proc loadConfig*(path: string): Config =
  let j = parseFile(path)
  result = Config(
    address: j{"address"}.getStr("127.0.0.1"),
    port: j{"port"}.getInt(8765),
    keySha256: j{"keySha256"}.getStr.toLowerAscii,
    buildUrl: j{"buildUrl"}.getStr,
    dir: j{"dir"}.getStr("/var/lib/rig"),
    esptool: j.words("esptool", @["esptool"]),
    sigrok: j.words("sigrok", @["sigrok-cli"]),
    curl: j.words("curl", @["curl"]),
    baud: j{"baud"}.getInt(460800))
  for name, b in j{"boards"}.getFields:
    let board = Board(chip: b{"chip"}.getStr, port: b{"port"}.getStr,
                      note: b{"note"}.getStr, autoReset: b{"autoReset"}.getBool(true))
    if not validName(name): raise newException(ValueError, "bad board name: " & name)
    if not knownChip(board.chip): raise newException(ValueError, name & ": unknown chip " & board.chip)
    if not board.port.isAbsolute: raise newException(ValueError, name & ": port must be a full path")
    result.boards[name] = board
