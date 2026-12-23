## Keeps a pattern going with nobody there: record frames, and get back a small
## GIF that repeats. WLED 16 plays one from its own storage with its Image
## effect, so this needs no new firmware. It knows nothing about dreams or
## browsers: anything that can give it colours can use it.
##
##   var t: Tape
##   for i in 0 ..< 500: t.add(rgb, i.float * 40)      # three bytes a light, ms
##   let kept = t.keep(30, 30, room = 400_000, seam = 25)
##   writeFile("fire.gif", kept.file)                  # or upload it to WLED
import gif, packets

type
  Tape* = object
    frames: seq[Bytes]
    at: seq[float]                # when each was, in ms
  Kept* = object
    loop*: Loop
    file*: Bytes                  # the GIF. Empty if there wasn't enough to keep
    seconds*: float

func len*(t: Tape): int = t.frames.len

func add*(t: var Tape; rgb: Bytes; ms: float) =
  t.frames.add rgb
  t.at.add ms

func seconds*(t: Tape): float =
  if t.len > 0: (t.at[^1] - t.at[0]) / 1000 else: 0.0

func hideSeam(t: var Tape; frames: int) =
  ## Fade the last few frames into the first, so that it comes round unnoticed.
  let n = min(frames, t.len div 3)
  if n < 1: return
  let body = t.len - n
  for i in 0 ..< n:
    let share = (i + 1) / (n + 1)
    for k in 0 ..< t.frames[i].len:
      t.frames[i][k] = uint8(int(t.frames[body + i][k].float * (1 - share) + t.frames[i][k].float * share + 0.5))
  t.frames.setLen body
  t.at.setLen body

func keep*(tape: Tape; width, height: int; room = high(int); seam = 0; shorten = false): Kept =
  ## A loop of at most `room` bytes, if that can be done: by showing fewer
  ## frames a second, or with `shorten` by stopping sooner once that would show.
  ## `seam` is how many frames to blend where the end meets the start: leave it
  ## at 0 for a clip that's meant to end.
  var t = tape
  while true:
    var u = t
    u.hideSeam(seam)
    if u.len < 2: return
    var delays: seq[int]
    for i in 0 ..< u.len:                           # rounding must not add up
      let ends = if i + 1 < u.len: u.at[i + 1] else: u.at[i] + (u.at[i] - u.at[i - 1])
      delays.add max(2, int(ends / 10 + 0.5) - int(u.at[i] / 10 + 0.5))
    for step in 1 .. (if shorten: 2 else: 4):
      let (frames, holds) = thin(u.frames, delays, step)
      result.loop = initLoop(frames, holds, width, height)
      result.file = result.loop.gif
      if result.file.len <= room: break
    var total = 0
    for d in result.loop.delays: total += d
    result.seconds = total / 100
    if result.file.len <= room or not shorten or t.len < 50: return
    let fits = int(t.len.float * 0.95 * room.float / result.file.len.float)
    t.frames.setLen max(40, fits)
    t.at.setLen max(40, fits)
