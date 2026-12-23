#!/usr/bin/env python3
"""Will this firmware start wherever the official one does? Compares the parts
a bootloader cares about.   compare.py ours.bin official.bin"""
import hashlib, struct, sys

def look(name):
    b = open(name, "rb").read()
    assert b[0] == 0xE9, f"{name} isn't an ESP32 image"
    check, at = 0xEF, 24
    for _ in range(b[1]):
        size = struct.unpack("<I", b[at + 4:at + 8])[0]
        for c in b[at + 8:at + 8 + size]: check ^= c
        at += 8 + size
    end = (at + 16) & ~15
    assert b[end - 1] == check, f"{name}: bad checksum"
    assert not b[23] or hashlib.sha256(b[:end]).digest() == b[end:end + 32], f"{name}: bad hash"
    text = lambda a, z: b[a:z].strip(b"\0").decode()
    print(f"{name}: {len(b)} bytes, checksum and hash good")
    return {"flash mode": ["QIO", "QOUT", "DIO", "DOUT"][b[2]], "flash size and speed": hex(b[3]),
            "chip": struct.unpack("<H", b[12:14])[0], "core": text(144, 176).split("-")[0],
            "WLED": b"0.15.4\0" in b, "fits its slot": len(b) <= 0x180000}

ours, theirs = look(sys.argv[1]), look(sys.argv[2])
for what in ours: print(f"  {what:<22}{ours[what]!s:<10}{theirs[what]!s:<10}{'same' if ours[what] == theirs[what] else 'DIFFERENT'}")
assert ours == theirs
assert b"Dreambox@" in open(sys.argv[1], "rb").read(), "the effect is missing"
