#!/usr/bin/env nim
## nim cpp.nims [folder]    compiles controller.nim to C++ for WLED, and puts it
##                          in ../nim or that folder, with a header. 32-bit, no
##                          operating system, memory from malloc.
## The firmware's build runs this by itself: see ../generate.py. Nothing it makes
## is committed. Files that come out the same aren't touched, so they aren't
## compiled again.
import std/[os, strutils]
let last = paramStr(paramCount())
let dest = if last.endsWith("cpp.nims"): thisDir() / ".." / "nim" else: absolutePath(last)
cd thisDir()
let tmp = dest / "cache"
rmDir tmp
mkDir dest
exec "nim cpp --hints:off --compileOnly --os:any --cpu:esp --mm:arc -d:useMalloc -d:danger " &
     "-d:float32only --exceptions:goto --panics:on --noMain:on --nimcache:" & quoteShell(tmp) & " controller.nim"
let source = "// Made by Nim from usermods/dreambox/source, by each build. Don't edit or commit it: change the Nim.\n"
# The build number counts this folder's commits. A shallow clone doesn't have them all, so there it's 0.
let commits = gorgeEx("git rev-list --count HEAD -- .")
let shallow = gorgeEx("git rev-parse --is-shallow-repository")
let build = if commits.exitCode == 0 and shallow.output.strip == "false": 21 + parseInt(commits.output.strip) else: 0
var
  header = source & "#pragma once\n#include <stdint.h>\n\n#define DREAMBOX_BUILD " & $build & "\n\n"
  made: seq[string]
proc put(name, text: string) =
  made.add name
  if not fileExists(dest / name) or readFile(dest / name) != text: writeFile dest / name, text
for file in listFiles(tmp):
  if not file.endsWith(".cpp"): continue
  let
    name = file.extractFilename.split('@')[^1][1 .. ^1].replace(".nim.cpp", ".cpp")
    code = readFile(file)
  put name, source & code
  if name == "controller.cpp":                    # its exports are the header
    for whole in code.splitLines:
      let line = whole.strip
      if line.startsWith("extern \"C\"") and line.endsWith(";"):
        header.add line.multiReplace(("N_LIB_PRIVATE N_NIMCALL(", ""), ("N_CDECL(", ""), (", clipRead)", " clipRead"), ("NIM_BOOL", "bool"), (", dream", " dream"), (")(", "("), ("NU8", "uint8_t"), ("NU32", "uint32_t"), ("NI32", "int32_t"),
                                     ("NI ", "int "), ("_0", "")) & "\n"
put "dream.h", header
let base = gorge("nim dump --hints:off --verbosity:0 --dump.format:json x 2>/dev/null")
let at = base.find("\"libpath\":\"") + len("\"libpath\":\"")
put "nimbase.h", readFile(base[at ..< base.find('"', at)] / "nimbase.h")
rmDir tmp
for file in listFiles(dest):
  if file.extractFilename notin made: rmFile file
echo "Dreambox: C++ made from Nim, build ", build
