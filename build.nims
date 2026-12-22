#!/usr/bin/env nim
## nim build.nims    checks the targets agree, then writes index.html
import std/[os, strutils]
cd thisDir()
let tmp = getTempDir() / "dreambox"
mkDir tmp
# No fused multiply-add: it rounds differently from JavaScript.
exec "nim c --hints:off -d:danger --passC:-ffp-contract=off -o:" & tmp / "same same.nim"
exec "nim js --hints:off -d:danger -d:nodejs -o:" & tmp / "same.js same.nim"
doAssert gorge(tmp / "same") == gorge("node " & tmp / "same.js"), "native and JS dream differently"
exec "nim js --hints:off -d:danger -o:" & tmp / "web.js web.nim"
writeFile "index.html", readFile("page.html").replace("@SCRIPT@", readFile(tmp / "web.js"))
echo "index.html built"
