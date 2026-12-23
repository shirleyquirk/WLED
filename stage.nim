## The whole show with nobody watching: a dream file, and the clip it was made
## from, if there is one. It does what the page does, from the same settings:
## plays the clip, or dreams, or anything between, then dithers and colours it.
## The controller runs this, and so does the page's preview.
import std/math
import dreambox, dither, gif, player, packets

type
  Fetch* = proc(at: int; into: var Bytes): int     # read the clip; gives how many bytes
  Clip = object
    lights: int                   # 0 = there isn't one
    palette: array[LoopInks, array[3, uint8]]
    at: int                       # where the next frame is
    left: int                     # how long this one has still to go, in 1/100 s
    last, next: Bytes             # a palette number for each light
    chunk: Bytes                  # a piece of the file, big enough for a frame
    starts: seq[int32]
  Stage* = object
    file*: Bytes                  # put the dream here, then `open`
    player: Player
    clip: Clip
    last, next, live: Frame       # levels, one a cell
    dots, nextDots: Frame         # shades, if they're dithered
    light: Light
    debt: Debt
    plain: bool                   # showing the clip in its own colours
    inks: array[MaxLevels, array[3, uint8]]
    repainted: bool               # in somebody else's colours

func lights*(s: Stage): int = s.player.cells * s.file.clump
func fps*(s: Stage): int = s.file.fps
func shades*(s: Stage): int = (if s.file.shades > 0: s.file.shades else: s.player.levels)
func hasClip*(s: Stage): bool = s.clip.lights > 0

func bytesFor*(cells, lights: int): int =
  ## Roughly the memory needed besides the file.
  cells * 13 + (if lights > 0: lights * 8 + 400 else: 0) + 500

proc advance(s: var Stage; fetch: Fetch) =
  ## Move the clip on by one step, round to its start at the end.
  template c: untyped = s.clip
  c.last = c.next
  c.left -= 100 div s.fps
  if c.left > 0: return
  for attempt in 0 .. 1:
    let got = fetch(c.at, c.chunk)
    var
      at = 0
      delay = 4
    if got > 0 and toOpenArray(c.chunk, 0, got - 1).frameAt(at, delay, c.next, c.starts):
      c.at += at
      c.left = max(1, c.left + delay)
      break
    c.at = LoopHeader                               # the end, or damaged: start again
  for cell in 0 ..< s.player.cells:
    var i = cell * s.file.clump + s.file.clump div 2
    if s.file.reversed: i = c.lights - 1 - i
    s.live[cell] = uint8(min(s.player.levels - 1, s.file.levelOf(c.next[i].int)))

proc show(s: var Stage) =
  ## From levels to dots.
  if s.file.shades == 0: return
  swap(s.dots, s.nextDots)
  for i, v in s.next: s.light[i] = s.file.bright(v.int)
  template leftOf(i: int): int = s.file.left(i)
  template rightOf(i: int): int = s.file.right(i)
  template belowOf(i: int): int = s.file.below(i)
  template xOf(i: int): int = s.file.pattern(i) and 7
  template yOf(i: int): int = s.file.pattern(i) shr 3
  ditherBy(s.light, s.nextDots, s.file.shades, Dither(min(s.file.dither, ord(high(Dither)))),
           s.debt, s.player.dice, leftOf, rightOf, belowOf, xOf, yOf)

proc step*(s: var Stage; dreaming: int; fetch: Fetch) =
  ## One frame. `dreaming` is 0..255: 0 = just the clip, 255 = cable out.
  let how = if s.hasClip: dreaming else: 255
  if how < 255: s.advance(fetch)
  swap(s.last, s.next)
  if how == 0:
    for i, v in s.live: s.next[i] = v
  else:
    let mix = if how == 255: Real(0) else: Real(pow(1 - how / 255, 2.5))
    s.player.dream(s.file, s.last, s.next, s.live, mix)
  s.plain = how == 0 and not s.repainted
  if not s.plain: s.show()

proc open*(s: var Stage; luck: uint32; clipSize: int; fetch: Fetch): bool =
  ## With `file` in place. `clipSize` is the size of the clip's file, if any:
  ## one that isn't the size this dream was made with isn't its clip.
  s.player.dice = initDice(luck)
  if not s.player.open(s.file): return
  let cells = s.player.cells
  s.last = newSeq[uint8](cells)
  s.next = s.last
  s.live = s.last
  s.plain = false
  s.repainted = false
  for v in 0 ..< MaxLevels:
    for c in 0 .. 2: s.inks[v][c] = s.file.colour(v, c)
  s.debt = @[]
  if s.file.shades > 0:
    s.dots = s.last
    s.nextDots = s.last
    s.light = newSeq[Real](cells)
  s.clip = Clip()
  if s.file.clipSize > 0 and s.file.clipSize == clipSize:
    s.clip.chunk = newSeq[uint8](max(LoopHeader, s.lights * 3 div 2 + 64))
    let got = fetch(0, s.clip.chunk)
    if got > 0 and toOpenArray(s.clip.chunk, 0, got - 1).loopHeader(s.clip.palette) == s.lights:
      s.clip.lights = s.lights
      s.clip.at = LoopHeader
      s.clip.next = newSeq[uint8](s.lights)
      s.clip.last = s.clip.next
      s.clip.starts = newSeq[int32](s.lights + 1)
    else: s.clip.chunk = @[]
  s.player.noise(s.next)
  s.step(255, fetch)
  true

func repaint*(s: var Stage; shade: int; r, g, b: uint8) =
  ## Use another palette, until `open`.
  s.inks[shade] = [r, g, b]
  s.repainted = true

func ownColours*(s: var Stage) =
  for v in 0 ..< MaxLevels:
    for c in 0 .. 2: s.inks[v][c] = s.file.colour(v, c)
  s.repainted = false

func colour*(s: Stage; light, fade: int): array[3, uint8] =
  ## Of one light, `fade` 0..255 of the way from the last frame to this one.
  var a, b: array[3, uint8]
  if s.plain:
    a = s.clip.palette[s.clip.last[light]]
    b = s.clip.palette[s.clip.next[light]]
  else:
    let cell = (if s.file.reversed: s.lights - 1 - light else: light) div s.file.clump
    if s.file.shades > 0:
      a = s.inks[s.dots[cell]]
      b = s.inks[s.nextDots[cell]]
    else:
      a = s.inks[s.last[cell]]
      b = s.inks[s.next[cell]]
  for c in 0 .. 2: result[c] = uint8((a[c].int * (255 - fade) + b[c].int * fade) div 255)
