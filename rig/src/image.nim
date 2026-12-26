## Checks an ESP32 image before it goes near a board.
import std/strutils

type
  Part* = enum
    app = "app"               ## only the program; settings on the board are kept
    full = "full"             ## the whole flash from address 0; settings are lost

const
  chips = {"esp32": 0, "esp32s3": 9, "esp32c3": 5}
  bootAt = {"esp32": 0x1000, "esp32s3": 0, "esp32c3": 0}
  appAt = 0x10000

func lookup[T](t: openArray[(string, T)]; k: string): T =
  for (a, b) in t:
    if a == k: return b
  raise newException(ValueError, "unknown chip " & k)

func knownChip*(chip: string): bool =
  for (a, _) in chips:
    if a == chip: return true

func flashOffset*(part: Part): int = (if part == app: appAt else: 0)

func checkImage*(data: string; chip: string; part: Part): string =
  ## Returns what is wrong, or "" if the image fits the chip.
  func header(at: int): string =
    if data.len < at + 24: return "image is too short"
    if data[at] != '\xE9': return "no ESP32 image at 0x" & at.toHex(5)
    let id = ord(data[at + 12]) or (ord(data[at + 13]) shl 8)
    if id != lookup(chips, chip):
      return "image is for chip id " & $id & ", not " & chip
  if data.len > 16 * 1024 * 1024: return "image is too big"
  case part
  of app: header(0)
  of full:
    let boot = header(lookup(bootAt, chip))
    if boot.len > 0: boot else: header(appAt)
