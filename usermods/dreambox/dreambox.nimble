version       = "0.1.0"
author        = "shirleyquirk"
description   = "Dreams from short clips, on a tree of lights"
license       = "EUPL-1.2"
srcDir        = "source"
bin           = @["controller"]     # C for the firmware, in nim/: see source/controller.nims

requires "nim >= 1.6"

import std/[compilesettings, os]

before build:
  rmDir "nim"                       # another version of Nim names its files differently

after build:
  cpFile querySetting(libPath) / "nimbase.h", "nim/nimbase.h"
