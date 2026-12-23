## Unpacks one GIF picture, in little memory: no dictionary, just a note of where
## each code's run began. The run a code stands for is always the last code's
## run plus one more, and that's already in the picture, so copy it from there.

const MostCodes* = 4096

func unpack*(src: openArray[uint8]; at: var int; dst: var openArray[uint8];
             starts: var openArray[int32]): int =
  ## `at` is where the picture's first byte (its code size) is, and moves past
  ## its end. Gives how many pixels it wrote. Damaged data gives a wrong
  ## picture, but never strays outside the arrays. `starts` needs a place for
  ## each code between clears: pixels + 1 is plenty, and so is MostCodes.
  if at < 0 or at >= src.len: return 0
  let root = src[at].int
  inc at
  if root < 2 or root > 8: return 0
  let
    clear = 1 shl root
    first = clear + 2                               # the first code for a run
    room = min(starts.len, MostCodes + 1 - first)
  var
    size = root + 1
    known = 0                                       # runs since the last clear
    held, bits = 0
    done = false
  while at < src.len and src[at] != 0:
    let ends = min(src.len - 1, at + src[at].int)
    for i in at + 1 .. ends:
      held = held or src[i].int shl bits
      bits += 8
      while bits >= size:
        let code = held and (1 shl size) - 1
        held = held shr size
        bits -= size
        if done: discard
        elif code == clear:
          known = 0
          size = root + 1
        elif code == clear + 1 or code >= first + min(known, room - 1) or result >= dst.len: done = true
        else:
          if known < room: starts[known] = int32(result)
          if code < clear:
            dst[result] = uint8(code)
            inc result
          else:
            let run = code - first
            # Up to and including the next run's first pixel. If that's this
            # very run, it's written just in time to be read.
            for k in starts[run].int .. starts[run + 1].int:
              if result < dst.len:
                dst[result] = dst[k]
                inc result
          if known < room: inc known
          if first + known - 1 == 1 shl size and size < 12: inc size
    at = ends + 1
  inc at                                            # past the empty block
