import pull, std/[json, random, strutils]
type
  In = object
    a: int32
    s: Str[64]
    c: array[3, array[3, int32]]
  T0 = object
    on: bool
    n: Str[64]
    sg: array[2, In]
var rng = initRand(5)
var bad, okBoth, rejBoth, differ, trip, onlyMine = 0
for k in 0 ..< 100_000:
  var v: T0
  v.on = rng.rand(1) == 1
  proc rs(s: var Str[64]) =
    s.n = rng.rand(64)
    for i in 0 ..< s.n: s.d[i] = char(if rng.rand(4) == 0: rng.rand(31) else: rng.rand(32 .. 126))
  rs v.n
  for g in v.sg.mitems:
    g.a = cast[int32](rng.rand(uint32)) ; rs g.s
    if rng.rand(9) == 0: g.a = int32.low
    for x in g.c.mitems: (for y in x.mitems: y = int32 rng.rand(-300 .. 300))
  var b: array[4096, char]
  var w: Writer
  write(b, w, v)
  var t = newString(w.n)
  for i in 0 ..< w.n: t[i] = b[i]
  let j = parseJson(t)                       # std/json must accept it
  var u: T0
  var r: Reader
  read(t, r, u)
  proc z(s: Str[64]): string = (for i in 0 ..< s.n: result.add s.d[i])
  if not done(t, r) or u.on != v.on or z(u.n) != z(v.n) or j["n"].getStr != z(v.n) or z(u.sg[1].s) != z(v.sg[1].s) or u.sg[0].c != v.sg[0].c or u.sg[1].a != v.sg[1].a or j["sg"][1]["a"].getInt != v.sg[1].a: inc bad
  else: inc trip
  # tiny buffer must report full, not overrun
  var sm: array[20, char]
  var w2: Writer
  write(sm, w2, v)
  if not w2.full: inc bad
  # damage it: must never crash
  var m = t
  for q in 0 .. rng.rand(3): m[rng.rand(m.high)] = char(rng.rand(1 .. 255))
  var r3: Reader
  var u3: T0
  read(m, r3, u3)
  let mine = done(m, r3)
  let std = try: (discard parseJson(m); true) except CatchableError: false
  if mine and std: inc okBoth elif not mine and not std: inc rejBoth else:
    inc differ
    if mine: inc onlyMine
    if differ mod 700 == 0:
      let e = try: (discard parseJson(m); "") except CatchableError as e: e.msg
      echo (if mine: "only ours accepts: " & e[max(0, e.len-70)..^1] else: "only std accepts at " & m[max(0,r3.at-25)..min(m.high,r3.at+10)].escape)
echo "round trips ", trip, " wrong ", bad, " | damaged: both accept ", okBoth, " both reject ", rejBoth, " differ ", differ, " (only ours accepts ", onlyMine, ")"
quit(if bad == 0: 0 else: 1)
