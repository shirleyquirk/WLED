## A JSON reader that walks the text in place: no tree, no heap, no exceptions.
{.push raises: [].}
type
  Text* = openArray[char]
  Span* = tuple[a, b: int]           # half-open, into the text
  Reader* = object
    at*: int
    bad*: bool
const maxDepth = 16

func ws(t: Text, r: var Reader) =
  while r.at < t.len and t[r.at] in {' ', '\t', '\n', '\r'}: inc r.at
func eat*(t: Text, r: var Reader, c: char): bool =
  ws(t, r)
  result = r.at < t.len and t[r.at] == c
  if result: inc r.at
func need(t: Text, r: var Reader, c: char) =
  if not eat(t, r, c): r.bad = true
func str*(t: Text, r: var Reader): Span =
  ## The raw text between the quotes, escapes left as they are.
  need(t, r, '"')
  result.a = r.at
  while not r.bad:
    if r.at >= t.len or t[r.at] < ' ': (r.bad = true; break)
    if t[r.at] == '"': break
    r.at += (if t[r.at] == '\\': 2 else: 1)
  result.b = r.at
  inc r.at
func skip*(t: Text, r: var Reader, depth = 0): Span =
  ## Steps over one value of any kind and says where it was.
  ws(t, r)
  result.a = r.at
  if r.bad or r.at >= t.len or depth > maxDepth: (r.bad = true; return)
  case t[r.at]
  of '"': discard str(t, r)
  of '{', '[':
    let obj = t[r.at] == '{'
    let close = if obj: '}' else: ']'
    inc r.at
    if not eat(t, r, close):
      while not r.bad:
        if obj: (discard str(t, r); need(t, r, ':'))
        discard skip(t, r, depth + 1)
        if eat(t, r, close): break
        need(t, r, ',')
  of '-', '0'..'9':
    while r.at < t.len and t[r.at] in {'0'..'9', '-', '+', '.', 'e', 'E'}: inc r.at
  else:
    let s = r.at
    while r.at < t.len and t[r.at] in 'a'..'z': inc r.at
    template w(lit: string): bool = r.at - s == lit.len and (block:
      var same = true
      for i in 0 ..< lit.len:
        if t[s + i] != lit[i]: same = false
      same)
    if not (w"true" or w"false" or w"null"): r.bad = true
  result.b = r.at
func num*(t: Text, r: var Reader, default = 0'i32): int32 =
  ## A whole number that fits; anything else is skipped and gives the default.
  let s = skip(t, r)
  if r.bad: return default
  var i = s.a
  let neg = t[i] == '-'
  if neg: inc i
  if i >= s.b: return default
  var v = 0'i64
  while i < s.b:
    if t[i] notin '0'..'9' or v > 214748364: return default
    v = v * 10 + ord(t[i]) - ord('0')
    inc i
  if v > int32.high.int64 + ord(neg): return default
  int32(if neg: -v else: v)
func same*(t: Text, s: Span, w: static string): bool =
  if s.b - s.a != w.len: return false
  for i in 0 ..< w.len:
    if t[s.a + i] != w[i]: return false
  true
template fields*(t: Text, r: var Reader, key, body: untyped) =
  ## Runs body for each key of an object; body must read or skip the value.
  need(t, r, '{')
  if not r.bad and not eat(t, r, '}'):
    while true:
      let key {.inject.} = str(t, r)
      need(t, r, ':')
      if r.bad: break
      body
      if r.bad or eat(t, r, '}'): break
      need(t, r, ',')
template items*(t: Text, r: var Reader, body: untyped) =
  need(t, r, '[')
  if not r.bad and not eat(t, r, ']'):
    while true:
      if r.bad: break
      body
      if r.bad or eat(t, r, ']'): break
      need(t, r, ',')
func done*(t: Text, r: var Reader): bool = (ws(t, r); not r.bad and r.at == t.len)
{.pop.}

# --- typed reading: fills a plain object, skips keys it doesn't have -----------
{.push raises: [].}
func hex(c: char): int =
  case c
  of '0'..'9': ord(c) - ord('0')
  of 'a'..'f': ord(c) - ord('a') + 10
  of 'A'..'F': ord(c) - ord('A') + 10
  else: -1
type Str*[N: static int] = object   ## a short string that needs no heap
  n*: int
  d*: array[N, char]
func add[N](o: var Str[N], c: char) =
  if o.n < N: (o.d[o.n] = c; inc o.n)
func u4(t: Text, i: int): int =
  for k in 0 ..< 4:
    let h = if i + k < t.len: hex(t[i + k]) else: -1
    if h < 0: return -1
    result = result * 16 + h
func read*[N](t: Text, r: var Reader, o: var Str[N]) =
  ws(t, r)
  if r.at >= t.len or t[r.at] != '"': (discard skip(t, r); return)
  let s = str(t, r)
  if r.bad: return
  o.n = 0
  var i = s.a
  while i < s.b:
    if t[i] != '\\': (o.add t[i]; inc i; continue)
    if i + 1 >= s.b: (r.bad = true; return)
    let e = t[i + 1]
    i += 2
    case e
    of 'n': o.add '\n'
    of 't': o.add '\t'
    of 'r': o.add '\r'
    of 'b': o.add '\b'
    of 'f': o.add '\f'
    of '"', '\\', '/': o.add e
    of 'u':
      var u = u4(t, i)
      i += 4
      if u in 0xD800 .. 0xDBFF and i + 1 < s.b and t[i] == '\\' and t[i + 1] == 'u':
        let lo = u4(t, i + 2)
        if lo notin 0xDC00 .. 0xDFFF: (r.bad = true; return)
        u = 0x10000 + (u - 0xD800) shl 10 + lo - 0xDC00
        i += 6
      if u < 0 or u in 0xD800 .. 0xDFFF: (r.bad = true; return)
      if u < 0x80: o.add char(u)
      elif u < 0x800: (o.add char(0xC0 or u shr 6); o.add char(0x80 or (u and 63)))
      elif u < 0x10000: (o.add char(0xE0 or u shr 12); o.add char(0x80 or (u shr 6 and 63)); o.add char(0x80 or (u and 63)))
      else: (o.add char(0xF0 or u shr 18); o.add char(0x80 or (u shr 12 and 63)); o.add char(0x80 or (u shr 6 and 63)); o.add char(0x80 or (u and 63)))
    else: (r.bad = true; return)
func read*(t: Text, r: var Reader, o: var bool) =
  let s = skip(t, r)
  if not r.bad and t[s.a] in {'t', 'f'}: o = t[s.a] == 't'
func read*(t: Text, r: var Reader, o: var int32) = o = num(t, r, o)
func read*[N, T](t: Text, r: var Reader, o: var array[N, T]) =
  var i = 0
  items(t, r):
    if i < o.len: read(t, r, o[i])
    else: discard skip(t, r)
    inc i
func read*[T: object](t: Text, r: var Reader, o: var T) =
  fields(t, r, k):
    block found:
      for name, f in o.fieldPairs:
        if same(t, k, name):
          read(t, r, f)
          break found
      discard skip(t, r)

# --- writing into a buffer the caller owns -------------------------------------
type Writer* = object
  n*: int
  full*: bool
func put(b: var openArray[char], w: var Writer, c: char) =
  if w.n < b.len: (b[w.n] = c; inc w.n)
  else: w.full = true
func raw(b: var openArray[char], w: var Writer, s: openArray[char]) {.noinline.} =
  for c in s: put(b, w, c)
func write*(b: var openArray[char], w: var Writer, v: bool) {.noinline.} = raw(b, w, if v: "true" else: "false")
func write*(b: var openArray[char], w: var Writer, v: int32) {.noinline.} =
  var d: array[10, char]
  var i = 0
  var u = if v < 0: 0'u32 - cast[uint32](v) else: uint32(v)
  if v < 0: put(b, w, '-')
  while true:
    d[i] = char(ord('0') + int(u mod 10))
    inc i
    u = u div 10
    if u == 0: break
  while i > 0: (dec i; put(b, w, d[i]))
func quoted(b: var openArray[char], w: var Writer, v: openArray[char]) {.noinline.} =
  const h = "0123456789abcdef"
  put(b, w, '"')
  for c in v:
    case c
    of '"', '\\': (put(b, w, '\\'); put(b, w, c))
    of '\n': raw(b, w, "\\n")
    of '\0' .. '\9', '\11' .. '\31': (raw(b, w, "\\u00"); put(b, w, h[ord(c) shr 4]); put(b, w, h[ord(c) and 15]))
    else: put(b, w, c)
  put(b, w, '"')
func write*[N](b: var openArray[char], w: var Writer, v: Str[N]) = quoted(b, w, toOpenArray(v.d, 0, v.n - 1))
func write*[N, T](b: var openArray[char], w: var Writer, v: array[N, T]) =
  put(b, w, '[')
  for i, x in v:
    if i != low(v): put(b, w, ',')
    write(b, w, x)
  put(b, w, ']')
func write*[T: object](b: var openArray[char], w: var Writer, v: T) =
  var first = true
  for name, f in v.fieldPairs:
    const (start, next) = ("{\"" & name & "\":", ",\"" & name & "\":")
    if first: raw(b, w, start) else: raw(b, w, next)
    first = false
    write(b, w, f)
  put(b, w, '}')
{.pop.}
