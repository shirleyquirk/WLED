## Tests of the parts that need no hardware.
import std/[random, strutils, unittest]
import ../src/[actions, config, image, relay, ws28]

const hz = 24_000_000

suite "LED decoding":
  test "a frame comes back exactly":
    var r = initRand(1)
    var bytes: seq[byte]
    for _ in 0 ..< 900: bytes.add byte(r.rand(255))
    let d = decode(encode(bytes, 3, hz), 3, hz)
    check d.frames.len == 1
    check d.frames[0].bytes == bytes
    check d.frames[0].strayBits == 0
    check d.badPulses == 0 and not d.idleHigh
    check d.timing.t0hMin in 250..350 and d.timing.t1hMax in 750..850
    check d.timing.periodMax in 1200..1300
  test "other channels are ignored":
    let d = decode(encode([1'u8, 2, 3], 3, hz), 4, hz)
    check d.frames.len == 0
  test "a frame already running when the capture starts is left out":
    let one = encode([255'u8, 0, 170], 0, hz)
    let cut = one[one.len div 2 .. ^1] & one
    let d = decode(cut, 0, hz)
    check d.frames.len == 1
    check d.frames[0].bytes == @[255'u8, 0, 170]
  test "a frame cut off by the end is left out":
    let one = encode([1'u8, 2, 3], 0, hz)
    check decode(one[0 ..< one.len - 7100], 0, hz).frames.len == 0
  test "a line that rests high is reported":
    var s = newSeq[byte](20_000)
    for b in s.mitems: b = 1
    check decode(s, 0, hz).idleHigh
  test "a glitch is counted and makes no bit":
    var s = encode([0'u8, 0, 0], 0, hz)
    s[7210] = 1                 # one sample, 42 ns, inside a low part
    let d = decode(s, 0, hz)
    check d.badPulses + d.frames[0].strayBits > 0
  test "random samples never crash it":
    var r = initRand(2)
    for _ in 0 ..< 200:
      var s = newSeq[byte](r.rand(5000))
      for b in s.mitems: b = byte(r.rand(255))
      discard decode(s, r.rand(7), hz)

proc fakeImage(id: int): string =
  result = repeat('\xFF', 0x10100)
  for at in [0, 0x1000, 0x10000]:
    result[at] = '\xE9'
    result[at + 12] = char(id)
    result[at + 13] = '\0'

suite "images":
  test "the right chip passes":
    check checkImage(fakeImage(0), "esp32", full) == ""
    check checkImage(fakeImage(9), "esp32s3", app) == ""
  test "the wrong chip, rubbish and short files don't":
    check checkImage(fakeImage(9), "esp32", app) != ""
    check checkImage(repeat('x', 0x10100), "esp32", full) != ""
    check checkImage("", "esp32", app) != ""
    check checkImage(fakeImage(0)[0 ..< 0x10010], "esp32", full) != ""

suite "names":
  test "only plain names are allowed":
    check validName("wled-16.0.1_esp32.bin")
    for bad in ["", "-x", ".hidden", "a/b", "../x", "a..b", "a b", "a;b", "a\n", repeat('a', 101)]:
      check not validName(bad)

suite "text":
  test "control characters are marked":
    check printable("a\e[31m\0b\r\n") == "a^[[31m.b\n"
  test "sha256":
    check sha256Hex("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

suite "WebSocket frames":
  test "the example in RFC 6455":
    check frame(1, "Hello", [0x37'u8, 0xfa, 0x21, 0x3d]) == "\x81\x85\x37\xfa\x21\x3d\x7f\x9f\x4d\x51\x58"
  test "all three lengths, arriving a piece at a time":
    for n in [0, 5, 125, 126, 65535, 65536, 200_000]:
      let data = repeat('x', n)
      var whole = "\x81"
      if n < 126: whole.add char(n)
      elif n < 65536: whole.add "\x7e" & char(n shr 8) & char(n and 255)
      else: whole.add "\x7f\0\0\0\0\0" & char(n shr 16) & char((n shr 8) and 255) & char(n and 255)
      whole.add data & "\x89\0"
      var inbox = ""
      var f: Incoming
      var got: seq[Incoming]
      for at in countup(0, whole.high, 1000):
        inbox.add whole[at .. min(at + 999, whole.high)]
        while takeFrame(inbox, f): got.add f
      check got.len == 2 and got[0].data == data and got[0].final and got[1].op == 9 and inbox == ""
  test "huge or masked frames are refused":
    var f: Incoming
    for bad in ["\x81\x7f\xff\xff\xff\xff\xff\xff\xff\xff", "\x81\x85abcd12345"]:
      var inbox = bad
      expect LinkError: discard takeFrame(inbox, f)
