# Dreambox

Working on this? Read [HANDOFF.md](HANDOFF.md) first.

An effect that plays short clips, dreams, or anything between. The dreambox page
watches a video, learns how each light behaves given its neighbours, and packs
that into a `.drm` file of about 50 KB. Its clip, shrunk to one pixel a light,
goes beside it as a `.gif`. This usermod plays both on the controller. The clip
repeats; the dream never does.

- Add videos with the page, or upload files at `/edit`.
- Pick the **Dreambox** effect. Name the segment `sea` to play `sea.drm`, or
  choose with the **Dream** slider.
- **Watching to dreaming** goes from the clip to the dream. Without `sea.gif`,
  `sea.drm` only dreams.
- **Speed** in the middle is the speed it was made at. **WLED palette** swaps
  its own colours for the selected palette.
- The Info page says what's playing, or what went wrong.

It needs about 60 KB of memory while it plays, and gives it back a second after
you change effect. It keeps no settings.

Build with `custom_usermods = dreambox`. The dreaming is written in Nim, in
`source/`, and the build turns it into C++ in `nim/`, so you need Nim 1.6.14:
`sudo apt install nim` on Ubuntu 24.04, or from nim-lang.org. `test/` checks it against frames from the Nim itself
(`source/frames.nim`). `test/effect.cpp` runs the effect itself in a
pretend WLED: speed, two segments, files replaced, updates and little memory.

`source/` also has the page (`nim build.nims` writes `index.html`: upload it at
`/edit` as `dreambox.htm`), the tool that finds a tree's lights from videos of
them blinking, one real tree's layout, and `NOTES.md`, what we learned. None of
that goes into the firmware.

The idea is Shannon's 1948 trick for imitating English, counting what follows
what and rolling dice, applied to lights and their neighbours. This usermod was
written by an AI, Claude, with Benjamin Shirley-Quirk.

`test/page/` tests the page: `test_page.py` in browsers made to misbehave,
`test_send.py` with a WLED that is slow to answer, `test_pairs.py` with one thing
started in the middle of another, `test_loops.py` with loops
recorded and opened again, `test_speed.py` with the speed slider, `test_map.py` with films of a pretend tree, `speed.py` to
see where the time goes, and
`test_iphone.py` in Safari on a simulated iPhone. Its two video clips are in the
public domain.
