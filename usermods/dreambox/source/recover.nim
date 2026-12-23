## Works out where a tree's lights are from videos of them blinking, on a
## computer with ffmpeg. The page does the same on a phone.
##
##   nim c -d:release recover.nim
##   ./recover [--strings:300,300,300] [--gap:16.67] [--to:folder] front.mov [side.mov ...]
##
## The first video is the front. --gap is the distance between lights in mm.
## A .dots file can stand in for a video: the lights already read from one.
##
## Writes to the folder:
##   tree-layout.json   every light's place, in cm, for anything to use
##   tree-map.txt       the same for the page: upload it to WLED at /edit
##   view1.dots ...     the lights as read from each video
##   check1.png ...     the result drawn over each video
import std/[json, math, os, osproc, parseopt, streams, strformat, strutils]
import blink, lay, packets, survey

proc size(video: string): (int, int) =
  ## As it's meant to be seen, and at most 1280 the long way.
  let png = getTempDir() / "recover-frame.ppm"
  let cmd = "ffmpeg -v error -y -i " & quoteShell(video) & " -frames:v 1 " & quoteShell(png)
  if execCmd(cmd) != 0: quit "ffmpeg can't read " & video
  let words = readFile(png)[0 ..< 40].splitWhitespace
  let (w, h) = (parseInt(words[1]), parseInt(words[2]))
  let s = min(1.0, 1280 / max(w, h))
  (int(w.float * s) div 2 * 2, int(h.float * s) div 2 * 2)

proc rate(video: string): float =
  let said = execProcess("ffprobe -v error -select_streams v:0 -show_entries stream=avg_frame_rate -of csv=p=0 " &
    quoteShell(video)).strip.strip(chars = {','}).split('/')
  parseFloat(said[0]) / (if said.len > 1: parseFloat(said[1]) else: 1.0)

proc frames(video: string; rate: float; w, h: int; each: proc(i: int; grey: string)) =
  let p = startProcess("ffmpeg", options = {poUsePath}, args = ["-v", "error", "-i", video, "-an",
    "-vf", &"fps={rate},scale={w}:{h}:flags=area,format=gray", "-f", "rawvideo", "-"])
  var i = 0
  while true:
    let s = p.outputStream.readStr(w * h)
    if s.len < w * h: break
    each(i, s)
    inc i
  p.close

proc read(video: string; strings: seq[int]; brightest: var string; w, h: var int): seq[Seen] =
  (w, h) = video.size
  brightest = newString(w * h)
  let
    (tw, th) = (w div 12, h div 12)
    rate = video.rate
  var
    times: seq[float]
    small: seq[Bytes]
  video.frames(rate, tw, th) do (i: int; grey: string):
    var b: Bytes
    for c in grey: b.add uint8(c)
    small.add b
    times.add i.float / rate
  let found = rounds(times, glows(small))
  if found.len == 0: quit video & " has no whole round of blinking in it"
  var
    lights = 0
    at: seq[int]
    k = 0
  for n in strings: lights += n
  for s in 0 ..< States:
    at.add int((found[0][0] + (found[0][1] - found[0][0]) * (s.float + 0.5) / States) * rate)
  var
    finder = initFinder(w, h, lights)
    bright = brightest
  let (fw, fh) = (w, h)
  video.frames(rate, w, h) do (i: int; grey: string):
    if i mod 10 == 0:
      for j, c in grey: bright[j] = max(bright[j], c)
    while k < States and at[k] == i:
      var q = newSeq[int](fw * fh)
      for j, c in grey: q[j] = c.int
      finder.look(k, q)
      inc k
  brightest = bright
  finder.seen(strings)

proc draw(s: Survey; places: seq[Spot]; which: int; dots: seq[Seen]; under: string; w, h: int;
          strings: seq[int]; name: string) =
  ## Red, green and blue for the strings, dim at the back. Yellow lines go from
  ## where a light was seen to where the map has it.
  const Hues = [[255, 80, 80], [80, 255, 80], [90, 150, 255], [255, 200, 60]]
  var rgb = newString(w * h * 3)
  for i in 0 ..< w * h:
    for c in 0 .. 2: rgb[i * 3 + c] = char(if under.len > 0: under[i].int * 2 div 5 else: 0)
  proc dot(x, y: float; ink: array[3, int]; r: int) =
    for dy in -r .. r:
      for dx in -r .. r:
        let (px, py) = (int(x) + dx, int(y) + dy)
        if px >= 0 and py >= 0 and px < w and py < h:
          for c in 0 .. 2: rgb[(py * w + px) * 3 + c] = char(ink[c])
  for d in dots:
    if places[d.light].on:
      let
        (x, y) = s.where(s.views[which], d.light)
        steps = max(1, int(hypot(x - d.x, y - d.y)))
      for k in 0 .. steps: dot(d.x + (x - d.x) * k.float / steps.float, d.y + (y - d.y) * k.float / steps.float, [230, 220, 0], 0)
  var light = 0
  for n, count in strings:
    for _ in 1 .. count:
      if places[light].on:
        let
          (x, y) = s.where(s.views[which], light)
          facing = cos(2 * PI * places[light].turn - s.views[which].about) > 0
        var ink = Hues[n mod Hues.len]
        if not facing:
          for c in ink.mitems: c = c * 2 div 5
        dot(x, y, ink, 1)
      inc light
  writeFile(name & ".ppm", &"P6 {w} {h} 255\n" & rgb)
  discard execCmd("ffmpeg -v error -y -i " & quoteShell(name & ".ppm") & " " & quoteShell(name))
  removeFile(name & ".ppm")

var
  strings = @[300, 300, 300]
  gap = 15000 / 900
  folder = "."
  videos: seq[string]
for kind, key, value in getopt():
  case kind
  of cmdArgument: videos.add key
  of cmdShortOption, cmdLongOption:
    case key
    of "strings":
      strings = @[]
      for n in value.split(','): strings.add parseInt(n)
    of "gap": gap = parseFloat(value)
    of "to": folder = value
    else: quit "What's --" & key & "?"
  of cmdEnd: discard
if videos.len == 0: quit "Give it a video. See the top of recover.nim."
createDir(folder)

var
  views: seq[seq[Seen]]
  unders: seq[string]
  sizes: seq[(int, int)]
for i, video in videos:
  var
    dots: seq[Seen]
    under = ""
    (w, h) = (720, 1280)
  if video.endsWith(".dots"):
    for line in lines(video):
      let p = line.splitWhitespace
      if p.len >= 4 and p[0][0] != '#':
        dots.add Seen(light: parseInt(p[0]), x: parseFloat(p[1]), y: parseFloat(p[2]), glow: parseFloat(p[3]))
  else:
    dots = video.read(strings, under, w, h)
    var text = &"# light, across, down (pixels of {w} x {h}), brightness\n"
    for d in dots: text.add &"{d.light} {d.x:.2f} {d.y:.2f} {d.glow:.3f}\n"
    writeFile(folder / &"view{i + 1}.dots", text)
  echo video, ": ", dots.len, " lights"
  views.add dots
  unders.add under
  sizes.add (w, h)

let
  s = survey(views, strings)
  places = s.spots
  high = s.tall * gap / 10                          # cm
  widest = s.broad * high
var
  map = $int(s.broad * 10000)
  lights = newJArray()
  light = 0
for n, count in strings:
  if s.strands[n].ok:
    let t = s.strands[n]
    echo &"string {n + 1}: {t.a} dark at the start, {t.count - t.b} at the end, runs ",
      (if places[light + t.b - 1].down > places[light + t.a].down: "down" else: "up")
  else: echo &"string {n + 1}: not enough seen"
  for i in 0 ..< count:
    let p = places[light]
    for v in [ord(p.on), int(p.turn * 10000), int(p.down * 10000), int(p.radius * 10000)]: map.add "," & $v
    var seen = newJArray()
    for v, dots in views:
      for d in dots:
        if d.light == light: seen.add %(v + 1)
    func round1(v: float): float = round(v * 10) / 10
    if p.on:
      lights.add %*{"light": light, "string": n + 1, "on": true,
        "x": round1(p.radius * widest * sin(2 * PI * p.turn)), "y": round1((1 - p.down) * high),
        "z": round1(p.radius * widest * cos(2 * PI * p.turn)), "seen": seen}
    else: lights.add %*{"light": light, "string": n + 1, "on": false, "seen": seen}
    inc light
echo &"{high:.0f} cm high, {2 * widest:.0f} cm across; typically within {s.error * gap / 10:.1f} cm of what was seen"
writeFile(folder / "tree-map.txt", map)
var rows: seq[string]
for l in lights: rows.add "  " & $l
let about = %*{"units": "cm. x: right, y: up from the lowest light, z: towards the first video's camera. The trunk is x = z = 0.",
  "light": "position on the wire, from 0. Those that aren't on hang in the trunk and have no place.",
  "seen": "which videos it was seen in. If none, its place is worked out from its neighbours."}
writeFile(folder / "tree-layout.json", "{\"about\": " & $about & ",\n\"strings\": " & $(%strings) &
  &",\n\"high\": {high:.1f}, \"across\": {2 * widest:.1f},\n\"lights\": [\n" & rows.join(",\n") & "\n]}\n")
for i in 0 ..< min(views.len, s.views.len):
  s.draw(places, i, views[i], unders[i], sizes[i][0], sizes[i][1], strings, folder / &"check{i + 1}.png")
