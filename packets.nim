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

func json*(rgb: Bytes): string =
  ## One web request, before WLED 16. It has to be the whole frame: 0.15.4
  ## paints everything black at the start of each message, so a frame sent in
  ## pieces would show only the last piece. Runs of one colour are shortened,
  ## and colours rounded a little to make more of them.
  var body = newStringOfCap(rgb.len * 3)
  let lights = rgb.len div 3
  func colour(i: int): string =
    result = "\""
    for c in 0 .. 2: result.add toHex(int(rgb[i * 3 + c] and 0xFC), 2)
    result.add '"'
  var i = 0
  while i < lights:
    let c = colour(i)
    var stop = i + 1
    while stop < lights and colour(stop) == c: inc stop
    if body.len > 0: body.add ','
    if stop - i > 2:                             # from, to, colour
      body.add $i & "," & $stop & "," & c
    else:
      stop = i + 1
      body.add c                                 # WLED carries on from the last
    i = stop
  # "nn": don't pass every frame on to other WLEDs in the house.
  "{\"udpn\":{\"nn\":true},\"seg\":{\"id\":0,\"i\":[" & body & "]}}"

const ping* = "p"                                  # WLED answers "pong" at once
const jsonDone* = "{\"seg\":{\"id\":0,\"frz\":false}}"   # give the lights back
