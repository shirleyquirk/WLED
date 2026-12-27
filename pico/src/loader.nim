## Talks to the boot loader in an ESP32's ROM, over serial. The protocol is
## Espressif's: docs.espressif.com/projects/esptool, "Serial Protocol".
import hal, text
{.push raises: [].}

type
  Chip* = enum
    unknown, esp32, esp32s3, esp32c3
  Loader* = object
    rest*: proc (ms: uint32) {.nimcall, raises: [].}   ## waits, keeping the rig alive
    chip*: Chip
    reply: array[128, byte]
    replyLen: int
    number: uint32            ## of the next block

const
  block0* = 1024              ## bytes in one write, the most the ROM takes
  imageId* = [unknown: -1, esp32: 0, esp32s3: 9, esp32c3: 5]
  bootAt* = [unknown: 0, esp32: 0x1000, esp32s3: 0, esp32c3: 0]
  chipName* = [unknown: "unknown", esp32: "esp32", esp32s3: "esp32s3", esp32c3: "esp32c3"]
  fastBaud = 460800'u32

proc put(b: byte) =
  var two = [0xDB'u8, 0]
  case b
  of 0xC0: (two[1] = 0xDC; hal_uart_write(two[0].addr, 2))
  of 0xDB: (two[1] = 0xDD; hal_uart_write(two[0].addr, 2))
  else: (var one = b; hal_uart_write(one.addr, 1))

proc sendPacket(op: byte; words: openArray[uint32]; data: openArray[byte]) =
  let n = words.len * 4 + data.len
  var sum = 0xEF'u8
  for b in data: sum = sum xor b
  var edge = 0xC0'u8
  hal_uart_write(edge.addr, 1)
  for b in [0'u8, op, byte(n and 255), byte(n shr 8), sum, 0, 0, 0]: put b
  for w in words:
    for s in [0, 8, 16, 24]: put byte((w shr s) and 255)
  for b in data: put b
  hal_uart_write(edge.addr, 1)

proc receive(l: var Loader; op: byte; ms: uint32): bool =
  ## Waits for the answer to op, and leaves it in l.reply without its framing.
  ## Without an answer, l.replyLen is 0.
  let start = hal_ms()
  l.replyLen = 0
  var
    inside, escaped = false
    n = 0
    got: array[64, byte]
  while hal_ms() - start < ms:
    let count = hal_uart_read(got[0].addr, 64)
    if count <= 0: (l.rest(1); continue)
    for i in 0 ..< count:
      let b = got[i]
      if b == 0xC0:
        if inside and n >= 10 and l.reply[0] == 1 and l.reply[1] == op:
          l.replyLen = n
          return true
        inside = true
        escaped = false
        n = 0
      elif not inside: discard
      elif b == 0xDB: escaped = true
      elif n < l.reply.len:
        l.reply[n] = if not escaped: b elif b == 0xDC: 0xC0 else: 0xDB
        escaped = false
        inc n

proc command(l: var Loader; op: byte; words: openArray[uint32]; data: openArray[byte] = [];
             ms = 3000'u32; answer = 0): bool =
  ## answer is how many bytes come before the status in the reply.
  sendPacket(op, words, data)
  l.receive(op, ms) and l.replyLen >= 10 + answer and l.reply[8 + answer] == 0

proc drop(l: var Loader; ms: uint32) =
  ## Throws away whatever arrives in the next ms.
  l.rest(ms)
  var junk: array[64, byte]
  while hal_uart_read(junk[0].addr, 64) > 0: discard

proc sync(l: var Loader; tries: int): bool =
  var hello: array[36, byte]
  for b in hello.mitems: b = 0x55
  hello[0] = 7; hello[1] = 7; hello[2] = 0x12; hello[3] = 0x20
  for _ in 0 ..< tries:
    if l.command(8, [], hello, 300):
      l.drop(100)             # it answers eight times
      return true
  false

proc start*(l: var Loader; board: cint): bool =
  ## Restarts the board into its boot loader and finds out what chip it is.
  hal_lines(board, resetLow = true, bootLow = true)
  l.rest(100)
  hal_uart_open(board, 115200)
  hal_lines(board, resetLow = false, bootLow = true)
  l.rest(100)
  hal_lines(board, resetLow = false, bootLow = false)
  if not l.sync(10): return false
  # A register that differs between chips.
  if not l.command(10, [0x40001000'u32]): return false
  var id = 0'u32
  for i in countdown(7, 4): id = id shl 8 or l.reply[i]
  l.chip = case id
    of 0x00F01D83'u32: esp32
    of 0x00000009'u32: esp32s3
    of 0x6921506F'u32, 0x1B31506F'u32, 0x4881606F'u32, 0x4361606F'u32: esp32c3
    else: unknown
  if l.chip == unknown: return true
  l.command(13, [0'u32, 0]) and                # connect the flash
    l.command(11, [0'u32, 16 * 1024 * 1024, 65536, 4096, 256, 0xFFFF])

proc speedUp*(l: var Loader; board: cint): bool =
  ## Not every board and wire manages the fast speed. One that goes quiet is
  ## restarted and stays at the slow one.
  discard l.command(15, [fastBaud, 0'u32])
  hal_uart_baud(fastBaud)
  l.drop(50)
  l.sync(3) or l.start(board)

proc beginWrite*(l: var Loader; at, size: uint32): bool =
  ## Erases too, which takes a while.
  let blocks = (size + block0 - 1) div block0
  l.number = 0
  if l.chip == esp32: l.command(2, [size, blocks, block0, at], ms = 120_000)
  else: l.command(2, [size, blocks, block0, at, 0'u32], ms = 120_000)

proc writeBlock*(l: var Loader; data: openArray[byte]): bool =
  ## Sends the next block, again if a byte was lost on the wire. A chip that
  ## didn't answer still waits for the end of the message. One that did must not
  ## get another end, which would start a message. A block with a bad checksum
  ## isn't written but has used up its number.
  const badChecksum = 7
  for _ in 0 ..< 5:
    let ok = l.command(3, [uint32(data.len), l.number, 0, 0], data)
    if ok or l.replyLen >= 10 and l.reply[9] == badChecksum: inc l.number
    if ok: return true
    if l.replyLen == 0:
      var edge = 0xC0'u8
      hal_uart_write(edge.addr, 1)
    l.drop(200)
  false

proc md5Matches*(l: var Loader; at, size: uint32; md5: array[16, byte]): bool =
  ## Asks the chip for the MD5 of what is now in its flash.
  if not l.command(19, [at, size, 0'u32, 0], ms = 60_000, answer = 32): return false
  var want: Text[32]
  want.addHex md5
  for i in 0 ..< 32:
    if char(l.reply[8 + i]) != want.d[i]: return false
  true

proc finish*(l: var Loader; board: cint) =
  ## Restarts the board into its program.
  hal_uart_close()
  hal_lines(board, resetLow = true, bootLow = false)
  l.rest(100)
  hal_lines(board, resetLow = false, bootLow = false)
{.pop.}
