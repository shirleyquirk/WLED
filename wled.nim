## Finding WLED controllers on the local network, and sending them light.
import std/[monotimes, nativesockets, net, sequtils, strutils, times]

type Found* = tuple[name, address: string]

const
  Realtime = Port(21324)          # WLED's default UDP port
  Dnrgb = 4.char                  # "RGB, starting at light n": any number of lights
  PerPacket = 489
  Linger = 2.char                 # seconds before WLED goes back to its own effects

iterator packets*(rgb: string): string =
  ## Split three bytes per light into packets WLED understands.
  for start in countup(0, rgb.len div 3 - 1, PerPacket):
    yield Dnrgb & Linger & chr(start shr 8) & chr(start and 255) &
          rgb[start * 3 ..< min(rgb.len, (start + PerPacket) * 3)]

proc sendLights*(socket: Socket; address, rgb: string) =
  for packet in packets(rgb): socket.sendTo(address, Realtime, packet)

# --- mDNS: ask everyone on the network a question, and wait a moment ---

type Kind = enum
  A = 1, Ptr = 12

func question(name: string; kind: Kind): string =
  result = "\0\0\0\0\0\1\0\0\0\0\0\0"              # one question
  for label in name.split('.'): result.add chr(label.len) & label
  result.add "\0\0" & chr(kind.ord) & "\x80\1"     # answer me directly, please

func number(s: string; at: int): int = s[at].ord shl 8 or s[at + 1].ord

func readName(s: string; at: var int): string =
  ## Names may end by pointing back at an earlier name.
  var
    p = at
    jumps = 0
  while s[p] != '\0':
    let n = s[p].ord
    if n >= 0xC0:
      if jumps == 0: at = p + 2
      inc jumps
      if jumps > 16: raise newException(ValueError, "name goes round in circles")
      p = s.number(p) and 0x3FFF
    else:
      if result.len > 0: result.add '.'
      result.add s[p + 1 .. p + n]
      p += n + 1
  if jumps == 0: at = p + 1

func addresses(reply: string): seq[Found] =
  ## Every "this name is at this address" in a reply.
  var at = 12
  for _ in 1 .. reply.number(4):
    discard reply.readName(at)
    at += 4
  for _ in 1 .. reply.number(6) + reply.number(8) + reply.number(10):
    let
      name = reply.readName(at)
      kind = reply.number(at)
      size = reply.number(at + 8)
    at += 10
    if kind == A.ord and size == 4:
      result.add (name, reply[at ..< at + 4].mapIt($it.ord).join("."))
    at += size

proc ask(name: string; kind: Kind; patience = 1200): seq[Found] =
  let socket = newSocket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
  defer: socket.close()
  socket.bindAddr(Port(0))
  socket.sendTo("224.0.0.251", Port(5353), question(name, kind))
  let until = getMonoTime() + initDuration(milliseconds = patience)
  while true:
    let left = (until - getMonoTime()).inMilliseconds.int
    var ready = @[socket.getFd]
    if left <= 0 or selectRead(ready, left) == 0: break
    var
      reply: string
      sender: string
      port: Port
    discard socket.recvFrom(reply, 9000, sender, port)
    try:
      for found in addresses(reply):
        if found notin result: result.add found
    except IndexDefect, ValueError: discard        # not for us, or garbled
    if kind == A and result.len > 0: break

proc findWleds*(): seq[Found] = ask("_wled._tcp.local", Ptr)

proc resolve*(host: string): string =
  ## An IP address for a name such as `wled-tree.local`.
  if host.isIpAddress: return host
  if host.endsWith(".local"):
    for found in ask(host, A):
      if cmpIgnoreCase(found.name, host) == 0: return found.address
  getHostByName(host).addrList[0]
