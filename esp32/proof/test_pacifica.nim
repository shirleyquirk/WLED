## Host differential test: Nim port vs WLED's own C++ text, byte for byte.
import fxmath, pacifica
{.compile("../main/ref_pacifica.cpp", "-O2 -w").}
proc cppPacifica(o: ptr Rgb, n: cuint, now: uint32, sp, it: uint8, a0, a1: ptr uint16, st: ptr uint32) {.importc: "cpp_pacifica".}
var bad, frames = 0
for sp in [0, 1, 64, 128, 255]:
  for it in [0, 128, 255]:
    for t0 in [0'u32, 1_000_000, 4_294_960_000'u32]:
      var s: Pacifica
      var a0, a1: uint16
      var st: uint32
      var a, b: array[300, Rgb]
      for f in 0'u32 ..< 200:
        let now = t0 + f * 23
        s.render(a, now, uint32(sp), uint32(it))
        cppPacifica(addr b[0], 300, now, uint8(sp), uint8(it), addr a0, addr a1, addr st)
        inc frames
        if a != b:
          inc bad
          if bad < 4: echo "diff sp=", sp, " it=", it, " now=", now, " ", a[0], b[0]
echo frames, " frames x 300 px, mismatching frames: ", bad
quit(if bad == 0: 0 else: 1)
