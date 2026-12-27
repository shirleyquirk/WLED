## How controller.nim is compiled: to C, which the firmware's build then compiles.
import std/strutils
switch "compileOnly"
switch "nimcache", thisDir() & "/../nim"
switch "header", "dream.h"
switch "noMain"
switch "os", "any"
switch "cpu", "esp"
switch "mm", "arc"
switch "threads", "off"
switch "define", "useMalloc"
switch "define", "float32only"
switch "define", "noSignalHandler"
switch "define", "release"          # keeps the bounds and overflow checks: controller.nim catches what they find

# The page's build number too: this folder's commits, after the 21 from before it moved into WLED.
let commits = gorgeEx("git -C " & thisDir() & " rev-list --count HEAD -- .")
if commits.exitCode == 0: switch "define", "build=" & $(21 + parseInt(commits.output))
