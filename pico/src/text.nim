## Text in fixed buffers. Nothing in the rig uses the heap.
{.push raises: [].}
type Text*[N: static int] = object
  n*: int
  d*: array[N, char]
  esc*: int                   ## how many layers of JSON string we are inside
  full*: bool                 ## something did not fit

func raw[N](t: var Text[N]; c: char) =
  if t.n < N: (t.d[t.n] = c; inc t.n)
  else: t.full = true

func putAt[N](t: var Text[N]; c: char; depth: int) =
  const h = "0123456789abcdef"
  if depth == 0: raw(t, c); return
  template p(x: char) = putAt(t, x, depth - 1)
  case c
  of '"', '\\': p '\\'; p c
  of '\n': p '\\'; p 'n'
  of '\t': p '\\'; p 't'
  of '\0' .. '\8', '\11' .. '\31', '\127':
    p '\\'; p 'u'; p '0'; p '0'; p h[ord(c) shr 4]; p h[ord(c) and 15]
  else: p c

func add*[N](t: var Text[N]; c: char) = putAt(t, c, t.esc)
func add*[N](t: var Text[N]; s: openArray[char]) =
  for c in s: putAt(t, c, t.esc)
func add*[N](t: var Text[N]; v: SomeInteger) =
  var d: array[20, char]
  var i = 0
  var u = if v < 0: 0'u64 - cast[uint64](int64(v)) else: uint64(v)
  if v < 0: t.add '-'
  while true:
    d[i] = char(ord('0') + int(u mod 10)); inc i
    u = u div 10
    if u == 0: break
  while i > 0: (dec i; t.add d[i])
func add*[N](t: var Text[N]; v: bool) = t.add(if v: "true" else: "false")
func addHex*[N](t: var Text[N]; bytes: openArray[byte]) =
  const h = "0123456789abcdef"
  for b in bytes: (t.add h[b shr 4]; t.add h[b and 15])
func clear*[N](t: var Text[N]) = (t.n = 0; t.esc = 0; t.full = false)
template view*(t: Text): untyped = toOpenArray(t.d, 0, t.n - 1)

func equal*(a, b: openArray[char]): bool =
  ## Takes the same time wherever the texts differ.
  if a.len != b.len: return false
  var d = 0
  for i in 0 ..< a.len: d = d or (ord(a[i]) xor ord(b[i]))
  d == 0
func find*(a, b: openArray[char]; at = 0): int =
  for i in at .. a.len - b.len:
    var j = 0
    while j < b.len and a[i + j] == b[j]: inc j
    if j == b.len: return i
  -1
func cstrLen*(a: openArray[char]): int =
  while result < a.len and a[result] != '\0': inc result
template cview*(a: untyped): untyped = toOpenArray(a, 0, cstrLen(a) - 1)
{.pop.}
