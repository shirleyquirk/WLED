// Does the generated C++ dream what the Nim dreams? Built for 32 bits, as on
// the controller:
//   g++ -m32 -std=c++11 -O2 -w -fsanitize=address,undefined -ffp-contract=off \
//       -I../../../lib/dreambox/src test.cpp ../../../lib/dreambox/src/*.cpp -o test
//   ./test tree.drm tree.frames          frames: from Nim itself, luck 4321
#include "dream.h"
#include <cstdio>
#include <cstring>
#include <vector>

static std::vector<uint8_t> read(const char* name) {
  std::vector<uint8_t> all;
  FILE* f = fopen(name, "rb");
  if (!f) return all;
  for (int c; (c = fgetc(f)) != EOF;) all.push_back(c);
  fclose(f);
  return all;
}

int main(int argc, char** argv) {
  if (argc != 3) return 2;
  auto file = read(argv[1]);
  const auto want = read(argv[2]);
  const int n = dreamOpen(file.data(), file.size(), 4321);
  if (n < 1) return printf("won't open\n"), 1;
  std::vector<uint8_t> a(n), b(n);
  dreamNoise(a.data(), n);
  const size_t frames = want.size() / n;
  size_t same = 0;
  while (same < frames) {
    dreamStep(file.data(), file.size(), a.data(), n, b.data(), n);
    a.swap(b);
    if (memcmp(a.data(), &want[same * n], n) != 0) break;
    same++;
  }
  printf("%d lights, speed %d, last colour %06x: %zu of %zu frames identical\n", n,
         (int)dreamSpeed(file.data(), file.size()), (unsigned)dreamColour(file.data(), file.size(), 6), same, frames);

  // Damaged files must be refused, or at least harmless.
  uint32_t r = 99;
  int opened = 0;
  for (int k = 0; k < 3000; k++) {
    auto hurt = file;
    for (int j = 0; j < 1 + k % 5; j++) {
      r = r * 1664525u + 1013904223u;
      const size_t reach = k % 2 || hurt.size() < 6000 ? hurt.size() : 6000;
      hurt[(r >> 8) % reach] = r;
    }
    if (k % 7 == 0) hurt.resize((r >> 4) % hurt.size());
    const int m = dreamOpen(hurt.data(), hurt.size(), 7);
    if (m < 1) continue;
    opened++;
    std::vector<uint8_t> x(m), y(m);
    dreamNoise(x.data(), m);
    for (int t = 0; t < 3; t++) { dreamStep(hurt.data(), hurt.size(), x.data(), m, y.data(), m); x.swap(y); }
  }
  printf("3000 damaged files: %d still opened, none crashed\n", opened);
  return same != frames;
}
