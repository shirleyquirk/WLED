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
switch "define", "danger"           # no bounds checks: player.open checks the file once instead
switch "panics", "on"               # a defect stops it, so nothing needs code to catch one

# The page's build number too: this folder's commits, after the 21 from before it moved into WLED.
let commits = gorgeEx("git -C " & thisDir() & " rev-list --count HEAD -- .")
if commits.exitCode == 0: switch "define", "build=" & $(21 + parseInt(commits.output))
