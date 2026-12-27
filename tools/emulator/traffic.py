#!/usr/bin/env python3
"""Counts what WLED sends and receives: left alone, with its page open, with Peek on, and with a page streaming to it.

    traffic.py FLASH.BIN [seconds for each, 10 if not given]        (from build.sh; it's copied first, not changed)

For 900 lights, over emulated Ethernet. Wi-Fi adds its own overhead and retries, which this can't show.
WLED tells other WLEDs about itself every 30 seconds, so give at least 60 to see that.
"""
import base64, collections, os, shutil, socket, struct, sys, tempfile, time
from controller import Controller

LIGHTS = 900
PIECE = 1350                                          # bytes of colour in each of the 2 pieces of a frame
TEXT, BINARY = 1, 2


class Socket:
    """WLED's WebSocket, /ws."""

    def __init__(self, port):
        self.link, self.rest = socket.create_connection(("127.0.0.1", port), timeout=5), b""
        self.link.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        key = base64.b64encode(bytes(16)).decode()
        self.link.sendall(("GET /ws HTTP/1.1\r\nHost: wled\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                           f"Sec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n").encode())
        while b"\r\n\r\n" not in self.rest:
            self._more()
        self.rest = self.rest.split(b"\r\n\r\n", 1)[1]

    def _more(self):
        piece = self.link.recv(65536)
        if not piece:
            raise SystemExit("WLED closed the WebSocket")
        self.rest += piece

    def send(self, kind, data):
        size = bytes([0x80 | len(data)]) if len(data) < 126 else b"\xfe" + struct.pack(">H", len(data))
        self.link.sendall(bytes([0x80 | kind]) + size + bytes(4) + data)

    def receive(self, seconds):
        """(kind, data), or None if nothing whole comes in time."""
        end = time.time() + seconds
        while True:
            if len(self.rest) >= 4 or (len(self.rest) >= 2 and self.rest[1] < 126):
                size, at = self.rest[1], 2
                if size == 126:
                    size, at = struct.unpack(">H", self.rest[2:4])[0], 4
                if len(self.rest) >= at + size:
                    whole = self.rest[0] & 15, self.rest[at:at + size]
                    self.rest = self.rest[at + size:]
                    return whole
            left = end - time.time()
            if left <= 0:
                return None
            self.link.settimeout(left)
            try:
                self._more()
            except TimeoutError:
                return None


def count_frames(ws, seconds):
    """Listens, and counts the Peek frames that come."""
    end, frames = time.time() + seconds, 0
    while (left := end - time.time()) > 0:
        got = ws.receive(left)
        frames += bool(got and got[0] == BINARY)
    return f"{frames / seconds:.1f} frames/s shown"


def stream_colours(ws, seconds):
    """Sends colours as the Dreambox page does: 25 frames/s in 2 pieces, a ping after each, at most 3 unanswered, 12 ms apart."""
    pieces = [bytes([BINARY, 0x41 if at else 0x40, 0, 0x0B, 1]) + struct.pack(">IH", at, PIECE) + bytes(PIECE) for at in (0, PIECE)]
    start = time.time()
    last = sent = landed = 0
    while (now := time.time()) < start + seconds:
        if sent - landed < 3 and now - last >= 0.012 and sent < 2 * ((now - start) * 25 + 1):
            ws.send(BINARY, pieces[sent % 2])
            ws.send(TEXT, b"p")
            sent, last = sent + 1, now
        got = ws.receive(0.003)
        landed += bool(got and got[1] == b"pong")
    return f"{landed / 2 / seconds:.1f} frames/s landed"


def read_capture(capture):
    """(time, size, start of the packet) for each."""
    with open(capture, "rb") as f:
        data = f.read()
    at = 24
    while at + 16 <= len(data):
        whole, part, kept, size = struct.unpack("<IIII", data[at:at + 16])
        if at + 16 + kept > len(data):
            break                                     # the last one, cut short
        yield whole + part / 1e6, size, data[at + 16:at + 16 + kept]
        at += 16 + kept


def packet_kind(packet):
    """Such as "TCP 80" or "ARP"."""
    if packet[12:14] == b"\x08\x06":
        return "ARP"
    if packet[12:14] != b"\x08\x00":
        return "type " + packet[12:14].hex()
    ip = packet[14:]
    after, name = (ip[0] & 15) * 4, {6: "TCP", 17: "UDP", 1: "ICMP", 2: "IGMP"}.get(ip[9], f"IP {ip[9]}")
    if name not in ("TCP", "UDP"):
        return name
    ports = struct.unpack(">HH", ip[after:after + 4])
    return f"{name} {80 if 80 in ports else ports[1]}"


def main(flash, seconds):
    parts = []

    def during(name, what):
        start = time.time()
        said = what()
        parts.append((name, start, time.time(), said))
        time.sleep(1)

    with tempfile.TemporaryDirectory() as folder:
        capture = os.path.join(folder, "net.pcap")
        copy = shutil.copy(flash, os.path.join(folder, "flash.bin"))
        with Controller(copy, capture=capture) as wled:
            one = wled.json("/json/cfg")["hw"]["led"]["ins"][0]
            third = LIGHTS // 3
            wled.get("/json/cfg", {"hw": {"led": {"total": LIGHTS, "ins": [
                {**one, "start": i * third, "len": third, "pin": [pin]} for i, pin in enumerate((4, 5, 13))]}}})
            time.sleep(3)
            count = wled.json("/json/info")["leds"]["count"]
            if count != LIGHTS:
                raise SystemExit(f"WLED has {count} lights, not {LIGHTS}")
            wled.get("/json/state", {"on": True, "seg": [{"id": 0, "start": 0, "stop": LIGHTS, "fx": 9}]})
            time.sleep(2)
            during("left alone", lambda: time.sleep(seconds))
            ws = Socket(wled.port)
            count_frames(ws, 1)
            during("page open", lambda: count_frames(ws, seconds))
            ws.send(TEXT, b'{"lv":true}')
            during("Peek on", lambda: count_frames(ws, seconds))
            ws.send(TEXT, b'{"lv":false}')
            count_frames(ws, 1)
            during("a page streaming", lambda: stream_colours(ws, seconds))
        found = list(read_capture(capture))

    # Only WLED sends from TCP port 80, so that packet's sender is its address.
    mine = next(p[6:12] for _, _, p in found if packet_kind(p) == "TCP 80" and p[14 + (p[14] & 15) * 4:][:2] == b"\0\x50")
    for name, start, end, said in parts:
        print(f"{name}, {end - start:.0f} s" + (f": {said}" if said else ""))
        for way, ours in ("sent", True), ("received", False):
            now = [(size, packet_kind(p)) for at, size, p in found if start <= at <= end and (p[6:12] == mine) == ours]
            kinds = ", ".join(f"{k} x{n}" for k, n in collections.Counter(k for _, k in now).most_common())
            print(f"  {way:8} {len(now) / (end - start):6.2f} packets/s {sum(s for s, _ in now) * 8 / (end - start) / 1000:7.1f} kbit/s  {kinds}")


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        raise SystemExit(__doc__)
    main(sys.argv[1], int(sys.argv[2]) if len(sys.argv) == 3 else 10)
