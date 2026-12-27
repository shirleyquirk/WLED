## Runs the checks that need only a computer: nim test.nims
import std/os
withDir thisDir():
  for t in ["test_effects", "test_patches"]:
    # A patch player is big, so give it room on the stack.
    exec "sh -c 'ulimit -s unlimited; nim c -r --hints:off -d:release --path:. -o:out/" & t & " test/" & t & ".nim'"
  # Dreambox's own engine, run as an effect.
  exec "gunzip -c ../usermods/dreambox/test/plain.drm.gz > out/plain.drm"
  exec "nim c -r --hints:off -d:release --path:. --path:../usermods/dreambox/source -o:out/test_dreambox test/test_dreambox.nim out/plain.drm"
