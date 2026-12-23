# What we found out

Things that cost time, or that the code can't tell you.

## Finding the lights

- **Who is next to whom is everything.** With an even spiral, on pretend trees,
  the pixel "above" was right 0% of the time. Measured, 76% on the worst of 60
  and 89% on a typical one. Dreams on a wrong map look random.
- **A blinked number per light beats any sweep.** A wedge or ring is drawn using
  the map you're trying to fix. A number doesn't depend on it.
- **Show every bit twice, once inverted.** The difference cancels the room, the
  exposure, and the tree, and its sign is the bit.
- **One light in six at a time**, so lit ones are far enough apart to tell.
- **Pretend trees hid the hard parts.** 3,181 of 3,181 lights right on them,
  then a real video had what they lacked:
  - Baubles and glints blink the same number as the light they reflect. Keep every
    candidate and pick the run along the string that hangs together.
  - A hand drifts 30 pixels in one round. All of a lot's pictures show the same
    lights, so they line up with each other; a string doesn't zigzag, so that
    lines up the lots.
  - Branches make the outline uneven, so each stretch has its own distance out.
  - You *can* see lights through the tree near the top.
- **Take the gap between lights from the widest ones seen.** The typical gap is
  foreshortened, and with too short a string the search loses a turn.
- **Count turns by searching, not by unwinding dot to dot.** One bad dot early on
  used to put a whole string out.
- **Two views matter for loose ends.** With one, the trunk isn't told apart from
  the front of the tree, and the width comes out about 30% too big.
- **The ruler is the wire.** 16.67 mm a light gave 99 x 115 cm for a tree its
  owner had put at about 100 x 120.

Still weak: loose ends. Two readings of the same video put the first string's at
36 and 52 lights. On pretend trees from one view, only about one in six of those
lights is caught. That's what the sliders are for.

## WLED

- **The Image effect (WLED 16) plays a GIF from the controller's own storage.** On a
  strip, light n shows pixel n, so 900 lights are a 30 x 30 GIF. This is how the
  blinks, saved loops and videos run with no phone and no new firmware. It only
  replays: endless dreaming needs the Dreambox effect. `tape.nim` makes such a GIF
  from anything that can give it colours.
- **Live from a web page:** DDP over WebSocket `/ws` on 16. On 0.15, one whole
  frame per POST to `/json/state`: it paints the segment black before each one.
- 0.15 holds replies back for up to a second. Pace on ping and pong instead.
- A page left open in the background can starve the controller. Let go when hidden.
- `/upload` says yes even if storage fills up. Check the size at `/edit?func=list`.
- Uploading a page or a GIF at `/edit` leaves settings alone.

## Phones

- An iPhone loads nothing of a video but its size until it's told to play.
- In Low Power Mode it won't play one without a tap. `play()` says
  `NotAllowedError`: show that, never swallow it.
- **Never assume `play()` worked.** The page used to ask once. If a phone refused,
  forgot, or undid that, it stuck: "Waiting for the video", or frozen on the first
  frame in the clip's colours. It came and went, on the first iPhone, and survived
  a morning of swapping builds. Later that morning it also showed one frame and
  then black, and said it couldn't play a clip that it played a moment later.
  `test/page` does all of those on purpose, and at random, and build 20 sticks just
  so. `footage.nim` keeps asking until the picture moves, opens it again if it
  doesn't, and can tell you what happened.
- Frame rate when broadcasting is all about how long WLED takes to answer, not
  about the page (2 to 12 ms a frame on a computer). A frame is two pieces. Waiting for each
  answer gave 5 frames a second at 80 ms an answer; three pieces on their way at
  once gives 15. `test/page/test_send.py` measures it. The page shows the delay
  when it's long. WLED lets its Wi-Fi sleep unless told not to, which adds some.
- **Drawing the preview cost more than dreaming.** 900 circles through the canvas,
  twice, took a slow processor from 25 frames a second to 13-19. Now each light's
  pixels are worked out once and printed, and the small picture is drawn every
  third time, if it's on the screen. `test/page/speed.py` measures every path.
- A page served by the controller is http, so it can't use the camera, or decode
  GIFs with `ImageDecoder`. Hence filming with the camera app, and `giffile.nim`.

## Speed

One step is always 40 ms of the source, however fast it plays, because that's what
the dice learn. Slower, a step takes several frames and the picture fades from one
to the next. Faster, a frame takes several steps, and a video plays faster by
itself. It isn't learnt from then, or the dream would learn to skip and be sped up
twice, so it plays at its own speed for the first ten seconds.

## The page

A review found twenty bugs, and nearly all were one thing started in the middle
of another. Four rules in `web.nim` see to that now. Keep them, and add new
buttons to `test/page/test_pairs.py`.

- It's in one `Mode` at a time, and only `go` changes it.
- A long job (reading a map, a queue of videos, sending files) calls `hold`, and
  the other controls wait until `release`.
- Files reach the controller only through `put`. It checks the room first and the
  size after, because WLED says yes to a file before it has tried to store it.
- Opening a file takes time, so `footage.open` ignores one that a later pick has
  overtaken.

## Pixels on a tree

Two ways. A *run of lights* acts as one pixel, with its neighbours worked out from
where they are. *Soft dots* are a square grid, dreamt and dithered like a flat panel,
and each light blends the four dots nearest it. The grid is simpler and looks
better: neighbours are certain, nothing steps, and laying the picture differently
or turning it doesn't make it forget. A loop opened again has a colour for each
light and no picture, so it still uses runs.

"The grid behind it", under the picture, shows the dots before the tree looks at
them, with a speck where each light is looking. It's the quickest way to see how
much of a clip the tree misses. It draws the picture as often as it repeats, so the
lights can be dragged and pinched over it. Tiled pictures still dream as one panel:
the dice don't know that the left edge meets the right.

A still picture has nothing in it to learn movement from, so its dream just sits
there. Spin moves the lights over it instead.

On the controller, a grid saves the 8 bytes a cell of neighbours, and needs 4 bytes
a light (where it looks, in 1/256ths of a dot) and four multiplies a colour. The file
format has no room for that yet, so for now each light takes its nearest dot there.

## Nim 1.6

- In JavaScript, `for v in s.views` copies each whole object, seqs and all. One
  loop like that made the survey 40 times slower. Use an index and a template.
- In JavaScript, xor of uint32 can come out negative. Use the top 24 bits.
- `mpairs` over an array of arrays makes C++ that won't compile.
- In an `importjs` pattern a bare `@` means "all the arguments", even in quotes.
- `out` is a reserved word.
- In JavaScript, `uint8(x)` of a float doesn't drop the fraction. Write
  `uint8(int(x))`.

## To do

- [ ] Work the map out in the page itself, from two real phone videos on the
      phone. It's in there and passes its tests on a computer, but nobody has done
      it on an iPhone since the light reader was fixed; the map in use came from
      `recover`.
- [ ] Flash the Dreambox firmware. It passes its tests and has never run on a real
      board.
- [ ] See what "Disable WiFi sleep" does for the frame rate on the tree.
- [ ] Soft dots in the Dreambox firmware: a new file format, and blending in `stage.nim`.
