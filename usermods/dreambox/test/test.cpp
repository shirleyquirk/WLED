// Does the generated C show what the Nim shows? Built for 32 bits, as on
// the controller:
//   see "Test the dream engine" in .github/workflows/dreambox.yml
//   ./test dots.drm dots.gif dots.frames      frames: made by frames.nim
extern "C" {
#include "dream.h"
}
#include <cstdio>
#include <cstring>
#include <vector>

typedef std::vector<uint8_t> Bytes;
static Bytes clip;

extern "C" int32_t clipRead(int32_t at, uint8_t* into, int32_t bytes) {
  if (at < 0 || at >= (int32_t)clip.size()) return 0;
  const int32_t n = std::min(bytes, (int32_t)clip.size() - at);
  memcpy(into, &clip[at], n);
  return n;
}

static Bytes read(const char* name) {
  Bytes all;
  FILE* f = fopen(name, "rb");
  if (!f) return all;
  for (int c; (c = fgetc(f)) != EOF;) all.push_back(c);
  fclose(f);
  return all;
}

static uint8_t* lastRoom;
static int open(const Bytes& file, uint32_t luck) {
  lastRoom = dreamRoom(file.size());
  memcpy(lastRoom, file.data(), file.size());
  return dreamOpen(luck, clip.size());
}

int main(int argc, char** argv) {
  if (argc != 4) return 2;
  NimMain();
  const Bytes file = read(argv[1]), good = clip = read(argv[2]), want = read(argv[3]);
  const int n = open(file, 4321);
  if (n < 1) return printf("won't open\n"), 1;
  const size_t frames = want.size() / (n * 3);
  size_t same = 0;
  for (; same < frames; same++) {
    dreamStep(std::min<size_t>(255, same));
    int bad = 0;
    for (int i = 0; i < n; i++) {
      const uint8_t* w = &want[(same * n + i) * 3];
      if (dreamColour(i, same & 255) != (uint32_t(w[0]) << 16 | w[1] << 8 | w[2])) bad++;
    }
    if (bad) break;
  }
  printf("%s: %d lights, %d a second, %s: %zu of %zu frames identical\n", argv[1], n, (int)dreamFps(),
         dreamHasClip() ? "with a clip" : "no clip", same, frames);

  // Damaged files must be refused, or at least harmless.
  uint32_t r = 99;
  int opened = 0, caught = 0;
  for (int k = 0; k < 2000; k++) {
    Bytes hurt = file;
    clip = good;
    for (int j = 0; j < 1 + k % 5; j++) {
      r = r * 1664525u + 1013904223u;
      Bytes& which = k % 3 == 0 && !clip.empty() ? clip : hurt;
      const size_t reach = k % 2 || which.size() < 6000 ? which.size() : 6000;
      which[(r >> 8) % reach] = r;
    }
    if (k % 7 == 0) hurt.resize(1 + (r >> 4) % (hurt.size() - 1));
    const int m = open(hurt, 7);
    if (m < 1) continue;
    opened++;
    for (int t = 0; t < 4; t++) {
      dreamStep(t * 85);
      for (int i = 0; i < m; i++) dreamColour(i, 128);
    }
    if (dreamProblem()[0] && !caught++) printf("a check failed: %s\n", dreamProblem());
  }
  printf("2000 damaged files: %d still opened, none crashed, %d failed a check\n", opened, caught);

  // A failed check has to close the show, not the program. Files are checked as they
  // open, so break some while they play, to have checks fail all over the engine.
  clip = good;
  int broke = 0, wrong = 0;
  for (int k = 0; k < 1000; k++) {
    open(file, 7);
    uint8_t* const inside = lastRoom;
    for (int j = 0; j < 1 << k % 12; j++) {
      r = r * 1664525u + 1013904223u;
      inside[(r >> 8) % file.size()] = r;
    }
    for (int t = 0; t < 6 && !dreamProblem()[0]; t++) {
      dreamStep(t * 51);
      for (int i = 0; i < n && !dreamProblem()[0]; i++) dreamColour(i, 128);
    }
    if (!dreamProblem()[0]) continue;
    broke++;
    if (dreamColour(0, 0) || dreamFps() || open(file, 7) != n || dreamProblem()[0]) wrong++;
  }
  printf("1000 broken while playing: %d failed a check, %d of those badly\n", broke, wrong);
  open(file, 7);
  const bool fine = !dreamProblem()[0];
  dreamColour(n, 0);
  const bool stopped = fine && dreamProblem()[0];
  dreamStep(255);
  const bool dark = dreamColour(0, 0) == 0 && dreamFps() == 0;
  const bool again = open(file, 7) == n && !dreamProblem()[0];
  printf("a light too far: %s\n", stopped && dark && again ? "caught, and it opens again" : "NOT handled");
  dreamClose();
  return same != frames || caught || !broke || wrong || !(stopped && dark && again);
}
