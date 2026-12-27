"""Runs WLED on an emulated ESP32, in Espressif's QEMU, for tests to talk to.

The network is an emulated Ethernet card, as this QEMU has no Wi-Fi, and there's no LED output: see shim/.
"""
import json, os, re, socket, subprocess, threading, time, urllib.error, urllib.parse, urllib.request

QEMU = os.environ.get("QEMU", "qemu-system-xtensa")
CHOICE, SLOTS = 0xE000, (0x10000, 0x190000)           # from tools/WLED_ESP32_4MB_1MB_FS.csv


def free_port():
    with socket.socket() as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class Controller:
    """A QEMU process running WLED, and the local ports that lead to it.

    A context manager. Entering starts QEMU and waits until WLED answers over HTTP. Leaving kills QEMU,
    also after an error, which frees the ports. The flash image is the caller's, and is kept.
    """

    def __init__(self, flash, udp=(), capture=None):
        """
        flash: path of a 4 MB image of the ESP32's flash chip: bootloader, firmware, settings and files.
            build.sh makes one. QEMU writes to it, so what WLED stores is there the next time too.
        udp: WLED's UDP ports to make reachable. `self.udp[port]` is the local port that leads to each.
        capture: path of a file to record all network traffic in, in pcap format.
        """
        self.flash, self.port, self.log = flash, free_port(), b""
        self.udp = {port: free_port() for port in udp}
        self.capture = capture

    def __enter__(self):
        self.qemu = subprocess.Popen(
            [QEMU, "-M", "esp32", "-display", "none", "-monitor", "none", "-serial", "stdio",
             "-drive", f"file={self.flash},if=mtd,format=raw",
             "-global", "driver=timer.esp32.timg,property=wdt_disable,value=true",
             "-nic", f"user,id=net,model=open_eth,hostfwd=tcp:127.0.0.1:{self.port}-:80"
             + "".join(f",hostfwd=udp:127.0.0.1:{here}-:{there}" for there, here in self.udp.items())]
            + (["-object", f"filter-dump,id=capture,netdev=net,file={self.capture}"] if self.capture else []),
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        threading.Thread(target=self._listen, daemon=True).start()
        try:
            self.wait()
        except BaseException:
            self.__exit__()                           # Python doesn't, if entering fails
            raise
        return self

    def __exit__(self, *_):
        self.qemu.kill()
        self.qemu.wait()

    def _listen(self):
        for piece in iter(lambda: self.qemu.stdout.read1(65536), b""):
            self.log += piece

    def send_serial(self, data):
        """Sends bytes to its serial port. What it answers ends up in `log`."""
        self.qemu.stdin.write(data)
        self.qemu.stdin.flush()

    def get(self, path, send=None, timeout=20):
        data = None if send is None else json.dumps(send).encode()
        ask = urllib.request.Request(f"http://127.0.0.1:{self.port}{path}", data, {"Content-Type": "application/json"})
        direct = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        with direct.open(ask, timeout=timeout) as reply:
            return reply.read()

    def json(self, path, send=None, timeout=20):
        return json.loads(self.get(path, send, timeout))

    def wait(self, seconds=120):
        """Waits until WLED answers over HTTP. Gives its /json/info."""
        end = time.time() + seconds
        while time.time() < end:
            try:
                return self.json("/json/info", timeout=3)
            except (OSError, ValueError):
                time.sleep(0.5)
        raise SystemExit("It doesn't answer. The end of its log:\n" + self.log[-3000:].decode(errors="replace"))

    def restarted(self, before):
        """Waits for a restart. `before` is the moment it last started, by our clock."""
        end = time.time() + 180
        while time.time() < end:
            now = self.wait()
            if time.time() - now["uptime"] > before + 5:
                return now
            time.sleep(1)
        raise SystemExit("It didn't restart")

    def post_file(self, path, field, name, data):
        """As a browser's form does it. Gives the reply's status line and page."""
        mark = "a-line-that-is-in-no-file"
        body = (f'--{mark}\r\nContent-Disposition: form-data; name="{field}"; filename="{name}"\r\n'
                "Content-Type: application/octet-stream\r\n\r\n").encode() + data + f"\r\n--{mark}--\r\n".encode()
        with socket.create_connection(("127.0.0.1", self.port), timeout=240) as link:
            link.sendall((f"POST {path} HTTP/1.1\r\nHost: wled\r\nContent-Length: {len(body)}\r\n"
                          f"Content-Type: multipart/form-data; boundary={mark}\r\nConnection: close\r\n\r\n").encode() + body)
            reply = b""
            while not re.search(rb"\r\n\r\n.*(</body>|!)", reply, re.S):
                try:
                    piece = link.recv(4096)
                except ConnectionResetError:          # it has said all it will
                    break
                if not piece:
                    break
                reply += piece
        return reply.decode(errors="replace")

    def files(self):
        """All it has stored, wsec.json (the passwords) too: {name: bytes}. The shim gives those."""
        names = [f["name"].lstrip("/") for f in self.json("/edit?func=list")] + ["wsec.json"]
        found = {}
        for name in names:
            try:
                found[name] = self.get("/emulator/file?path=/" + urllib.parse.quote(name))
            except urllib.error.HTTPError as e:
                if e.code != 404:
                    raise
        return found

    def update(self, firmware):
        """By WLED's own update page, with its checks. Gives /json/info after the restart."""
        before = time.time() - self.json("/json/info")["uptime"]
        with open(firmware, "rb") as f:
            reply = self.post_file("/update", "update", "firmware.bin", f.read())
        if "Update successful" not in reply:
            raise SystemExit("Update refused: " + re.sub(r"<[^>]*>|\s+", " ", reply)[-400:])
        return self.restarted(before)


def holds(flash, firmware):
    """Is this firmware, byte for byte, in one of the two slots?"""
    with open(firmware, "rb") as f:
        want = f.read()
    with open(flash, "rb") as f:
        whole = f.read()
    return any(whole[at:at + len(want)] == want for at in SLOTS)
