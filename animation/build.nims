## Builds the preview: nim build.nims. Then open page/index.html in a browser.
import std/os
withDir thisDir():
  exec "nim js --hints:off -d:danger -d:watch -o:page/tree.js webpatch.nim"
  exec "python3 fastcopy.py page/tree.js"
