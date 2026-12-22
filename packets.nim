## The ways WLED takes pixels, as bytes. `rgb` is three bytes per light.
import std/strutils

type Bytes* = seq[uint8]

func dnrgb*(rgb: Bytes): seq[Bytes] =
  ## UDP, port 21324. WLED returns to its own effects two seconds after the last.
  const most = 489
  for start in countup(0, rgb.len div 3 - 1, most):
    result.add @[4'u8, 2, uint8(start shr 8), uint8(start and 255)] &
               rgb[start * 3 ..< min(rgb.len, (start + most) * 3)]

func ddp*(rgb: Bytes; small: bool): seq[Bytes] =
  ## WebSocket, WLED 16 and later. Each must fit in one network packet, and
  ## that's less on an ESP8266 (`small`). The last one says "show it".
  let most = 3 * (if small: 172 else: 472)
  for at in countup(0, rgb.len - 1, most):
    let
      data = rgb[at ..< min(rgb.len, at + most)]
      flags = if at + most >= rgb.len: 0x41'u8 else: 0x40
    result.add @[2'u8, flags, 0, 0x0B, 1,         # 2 = "this is DDP"
                 uint8(at shr 24), uint8(at shr 16 and 255), uint8(at shr 8 and 255), uint8(at and 255),
                 uint8(data.len shr 8), uint8(data.len and 255)] & data

func json*(rgb: Bytes; small: bool): seq[string] =
  ## WebSocket, before WLED 16: slow, but it works.
  let most = if small: 50 else: 150
  for start in countup(0, rgb.len div 3 - 1, most):
    var colours: seq[string]
    for i in start ..< min(rgb.len div 3, start + most):
      colours.add "\"" & toHex(rgb[i * 3].int, 2) & toHex(rgb[i * 3 + 1].int, 2) &
                  toHex(rgb[i * 3 + 2].int, 2) & "\""
    result.add "{\"seg\":{\"id\":0,\"i\":[" & $start & "," & colours.join(",") & "]}}"

const jsonDone* = "{\"seg\":{\"id\":0,\"frz\":false}}"   # give the lights back
