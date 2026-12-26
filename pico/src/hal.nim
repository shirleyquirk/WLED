## The C functions of hal.h.
type
  Settings* {.importc: "settings_t", header: "hal.h", bycopy.} = object
    wifi_name*: array[33, char]
    wifi_password*, claude_hash*, rig_key*: array[65, char]
    relay*: array[128, char]
  Hash* {.importc: "hash_t", header: "hal.h", bycopy.} = object
{.push importc, header: "hal.h".}
var
  NET_CLOSED*, NET_OPENING*, NET_OPEN*: cint
{.pop.}
{.push importc, header: "hal.h", cdecl, raises: [].}
proc hal_ms*(): uint32
proc hal_poll*()
proc hal_random*(to: ptr uint8; n: cint)
proc hal_restart*()
proc hal_load*(s: ptr Settings)
proc hal_save*(s: ptr Settings)
proc hal_wifi_up*(): bool
proc hal_net_open*(slot: cint; host: cstring)
proc hal_net_state*(slot: cint): cint
proc hal_net_read*(slot: cint; to: pointer; n: cint): cint
proc hal_net_write*(slot: cint; src: pointer; n: cint): cint
proc hal_net_close*(slot: cint)
proc hal_console_read*(): cint
proc hal_console_write*(s: pointer; n: cint)
proc hal_uart_open*(board: cint; baud: uint32)
proc hal_uart_baud*(baud: uint32)
proc hal_uart_read*(to: pointer; n: cint): cint
proc hal_uart_write*(src: pointer; n: cint)
proc hal_uart_close*()
proc hal_lines*(board: cint; resetLow, bootLow: bool)
proc hal_powered*(board: cint): bool
proc hal_capture_hz*(): uint32
proc hal_capture_start*(inputs: cuint; to: ptr uint32; wordsEach: cint)
proc hal_capture_done*(): bool
proc hal_capture_stop*(counts: ptr cint; level: ptr bool)
proc hal_hash_start*(h: ptr Hash; md5: bool)
proc hal_hash_add*(h: ptr Hash; src: pointer; n: cint)
proc hal_hash_end*(h: ptr Hash; to: ptr uint8)
{.pop.}
