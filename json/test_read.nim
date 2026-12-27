import pull, std/[json, random, strutils]
type St = object
  on, bri, fx: int32
  col: array[3, int32]
proc parse(t: openArray[char], s: var St): bool =
  var r: Reader
  fields(t, r, k):
    if same(t, k, "bri"): s.bri = num(t, r)
    elif same(t, k, "seg"):
      items(t, r):
        fields(t, r, k2):
          if same(t, k2, "fx"): s.fx = num(t, r)
          elif same(t, k2, "col"):
            var i = 0
            items(t, r):
              let v = num(t, r)
              if i < 3: s.col[i] = v
              inc i
          else: discard skip(t, r)
    else: discard skip(t, r)
  done(t, r)
let good = """{"on":true,"bri":128,"n":{"x":[1,2,{"a":"q\"z"}]},"seg":[{"id":0,"fx":101,"col":[10,20,30]}],"f":-1.5e3}"""
var s: St
doAssert parse(good, s) and s.bri == 128 and s.fx == 101 and s.col == [10'i32, 20, 30]
# mutate and compare accept/reject with std/json; every read is bounds checked
randomize(1)
var agree, stricter, looser = 0
var ex: seq[string]
for i in 0 ..< 200_000:
  var m = good
  for _ in 0 .. rand(2):
    case rand(2)
    of 0: (if m.len > 0: m[rand(m.high)] = sample("{}[]\",:0129.-etrufalsn\\ x\n"))
    of 1: (if m.len > 1: (let p = rand(m.high); m.delete(p .. p)))
    else: (if m.len > 0: m.setLen(rand(m.high)))
  var x: St
  let a = parse(m, x)
  let b = try: parseJson(m).kind == JObject except CatchableError: false
  if a == b: inc agree
  elif b: inc stricter
  else: (inc looser; if ex.len < 4: ex.add m)
echo "agree ", agree, " stricter ", stricter, " looser ", looser
for e in ex: echo "  ", e.escape
# The known differences: malformed numbers pass, control characters in strings don't.
quit(if agree >= 199_000: 0 else: 1)
