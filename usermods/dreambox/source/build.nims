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
exec "nim c --hints:off --warnings:off -d:release -o:" & tmp / "surveyed -r surveyed.nim"
exec "nim js --hints:off -d:danger -o:" & tmp / "web.js web.nim"
# So one copy can be told from another: a number that goes up with every commit.
# This folder's commits, after the 21 from before it moved into WLED.
let build = "build " & $(21 + parseInt(gorge("git rev-list --count HEAD -- .")) +
  ord(gorge("git status --porcelain -- . ':!index.html'") != "")) & ", " & gorge("date +'%-d %b %H:%M'")
# Space on the controller is short, so squash the script, with the minifier that
# WLED's own pages get. It's Go, from git submodules: see docs/third-party-code.md.
let webui = thisDir() / "../../../tools/webui"
if findExe("go") != "" and fileExists(webui / "minify/go.mod"):
  withDir webui: exec "GOPROXY=off GOTOOLCHAIN=local GOWORK=off GOFLAGS=-mod=mod go build -trimpath -o " & tmp / "webui ."
  exec tmp / "webui js < " & tmp / "web.js > " & tmp / "small.js"
  mvFile tmp / "small.js", tmp / "web.js"
else: echo "Not squashed: that needs Go, and git submodule update --init"
writeFile "index.html", readFile("page.html").replace("@BUILD@", build).replace("@SCRIPT@", readFile(tmp / "web.js"))
echo "index.html built: ", build
