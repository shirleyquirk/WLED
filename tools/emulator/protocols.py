#!/usr/bin/env python3
"""Sets lights each way WLED can be told to, and reads them back over its serial port.

    protocols.py FLASH.BIN        (from build.sh; it's copied first, not changed)

JSON over HTTP and serial, DDP, WLED's own UDP (DRGB) and sACN. What's read back is
WLED's pixel buffer: the LED output isn't emulated, so pins, timing and colour order aren't tested.
"""
import json, os, shutil, socket, struct, sys, tempfile, time
from controller import Controller

DDP, DRGB, SACN = 4048, 21324, 5568
COUNT = 30                                            # WLED's default
GRADIENT = [(i * 8, 255 - i * 8, i) for i in range(COUNT)]


def ddp_packet(data):
    """A DDP packet with these colours, 3 bytes a light, from the first light on."""
    return struct.pack(">BBBBIH", 0x41, 1, 0x0B, 1, 0, len(data)) + data


def drgb_packet(data):
    """The same in WLED's own UDP format, DRGB."""
    return bytes([2, 2]) + data                       # back to normal after 2 seconds


def sacn_packet(data, universe=1):
    """The same in sACN (E1.31), which is DMX over a network."""
    data = data.ljust(512, b"\0")
    dmp = struct.pack(">HBBHHH", 0x7000 | (11 + len(data)), 2, 0xA1, 0, 1, len(data) + 1) + b"\0" + data
    frame = struct.pack(">HI64sBHBBH", 0x7000 | (77 + len(dmp)), 2, b"test", 100, 0, 1, 0, universe)
    root = struct.pack(">HH12sHI16s", 0x10, 0, b"ASC-E1.17\0\0\0", 0x7000 | (22 + len(frame) + len(dmp)), 4, b"q" * 16)
    return root + frame + dmp


def read_lights(wled):
    """Asks WLED over serial what colour each light is now: [(r, g, b), ...], or None if it doesn't answer."""
    for _ in range(4):
        start = len(wled.log)
        wled.send_serial(b"l")
        end = time.time() + 3
        while time.time() < end:
            for line in wled.log[start:].split(b"\n")[:-1]:
                if line.startswith(b"[") and b"," in line:
                    try:
                        return [(v >> 16 & 255, v >> 8 & 255, v & 255) for v in json.loads(line)]
                    except ValueError:
                        pass                          # cut short by other output
            time.sleep(0.02)
    return None


def wait_for_lights(wled, want, seconds=8):
    """Reads the lights until they are `want`, or time is up. Gives the last ones read."""
    end = time.time() + seconds
    while True:
        now = read_lights(wled)
        if now == want or time.time() > end:
            return now
        time.sleep(0.1)


def main(flash):
    failed = 0

    def check(name, good, got=""):
        nonlocal failed
        failed += not good
        print("ok  " if good else "FAIL", name, "" if good else got, flush=True)

    def expect(name, want):
        now = wait_for_lights(wled, want)
        check(name, now == want, now and now[:3])

    solid = lambda *colour: [colour] * COUNT
    data = bytes(v for light in GRADIENT for v in light)
    with tempfile.TemporaryDirectory() as folder, socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp:
        copy = shutil.copy(flash, os.path.join(folder, "flash.bin"))
        with Controller(copy, udp=(DDP, DRGB, SACN)) as wled:
            send = lambda port, packet: udp.sendto(packet, ("127.0.0.1", wled.udp[port]))
            wled.get("/json/state", {"on": True, "bri": 255, "transition": 0, "seg": [{"id": 0, "fx": 0, "col": [[1, 2, 3]]}]})
            expect("JSON over HTTP", solid(1, 2, 3))
            wled.send_serial(b'{"seg":[{"id":0,"col":[[16,32,48]]}]}')
            expect("JSON over serial", solid(16, 32, 48))
            for name, port, packet in ("DDP", DDP, ddp_packet(data)), ("UDP, DRGB", DRGB, drgb_packet(data)), ("sACN", SACN, sacn_packet(data)):
                send(port, packet)
                expect(name, GRADIENT)
                expect(f"{name}: back to normal when it stops", solid(16, 32, 48))
            wled.get("/json/state", {"seg": [{"id": 0, "fx": 9}]})
            time.sleep(1)
            first = read_lights(wled)
            time.sleep(0.5)
            second = read_lights(wled)
            check("an effect moves", first and second and first != second and len(set(first)) > 5, first and first[:3])
            check("it never crashed", b"Guru Meditation" not in wled.log and wled.log.count(b"\nAda") <= 1)
    return failed


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit(__doc__)
    sys.exit(1 if main(sys.argv[1]) else 0)
