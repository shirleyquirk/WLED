when not compileOption("threads") or compileOption("tlsEmulation"):
  {.error: "Needs --threads:on --tlsEmulation:off: each FreeRTOS task must have its own Nim error flag.".}
when not compileOption("panics"):
  {.error: "Needs --panics:on, so a bug reboots instead of raising.".}
