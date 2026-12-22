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
  let most = 3 * (if small: 165 else: 450)        # leaves room for a ping behind it
  for at in countup(0, rgb.len - 1, most):
    let
      data = rgb[at ..< min(rgb.len, at + most)]
      flags = if at + most >= rgb.len: 0x41'u8 else: 0x40
    result.add @[2'u8, flags, 0, 0x0B, 1,         # 2 = "this is DDP"
                 uint8(at shr 24), uint8(at shr 16 and 255), uint8(at shr 8 and 255), uint8(at and 255),
                 uint8(data.len shr 8), uint8(data.len and 255)] & data

func json*(rgb: Bytes; last: var Bytes; refresh: int; small: bool): seq[string] =
  ## WebSocket, before WLED 16: slow, so send only the lights that have changed
  ## enough to notice. `last` is what WLED has now. One in 24 is sent anyway,
  ## a different set for each `refresh`, in case something else changed it.
  const near = 3
  let most = if small: 480 else: 1320            # bytes that fit in one network packet
  if last.len != rgb.len: last = @[]
  var
    body = ""
    next = -1                                    # the light WLED would set next
  template finish =
    if body.len > 0: result.add "{\"seg\":{\"id\":0,\"i\":[" & body & "]}}"
    body = ""
    next = -1
  for i in 0 ..< rgb.len div 3:
    var same = last.len > 0 and (i + refresh) mod 24 != 0
    if same:
      for c in i * 3 .. i * 3 + 2:
        if abs(rgb[c].int - last[c].int) > near: same = false
    if same: continue
    if body.len > most - 60: finish()
    if body.len > 0: body.add ','
    if i != next: body.add $i & ","
    body.add '"'
    for c in i * 3 .. i * 3 + 2:
      body.add toHex(rgb[c].int, 2)
      if last.len > 0: last[c] = rgb[c]
    body.add '"'
    next = i + 1
  finish()
  if last.len == 0: last = rgb

const ping* = "p"                                  # WLED answers "pong" at once
const jsonDone* = "{\"seg\":{\"id\":0,\"frz\":false}}"   # give the lights back
