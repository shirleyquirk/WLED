"""Just enough of a WLED 16 for the page to talk to: it serves the page, says
what it is, and keeps what's uploaded."""
import http.server, json, os, threading


class Wled:
    def __init__(self, page, effects=("Solid", "Image@!"), delay=0):
        self.files, self.states = {}, []
        wled = self

        class Handler(http.server.BaseHTTPRequestHandler):
            def log_message(self, *_): pass

            def reply(self, body, kind="application/json", code=200):
                self.send_response(code)
                self.send_header("Content-Type", kind)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def do_GET(self):
                path = self.path.split("?")[0]
                if path == "/dreambox.htm":
                    self.reply(open(page, "rb").read(), "text/html")
                elif path.startswith("/clips/"):
                    self.reply(open(os.path.join(os.path.dirname(__file__), path[1:]), "rb").read(), "application/octet-stream")
                elif path == "/json/info":
                    self.reply(json.dumps({"ver": "16.0.1", "arch": "esp32", "release": "ESP32", "fs": {"u": 203, "t": 983}}).encode())
                elif path == "/json/effects":
                    self.reply(json.dumps(effects).encode())
                elif path == "/edit":
                    self.reply(json.dumps([{"name": k, "size": len(v)} for k, v in wled.files.items()]).encode())
                elif path[1:] in wled.files:
                    self.reply(wled.files[path[1:]], "application/octet-stream")
                else:
                    self.reply(b"", code=404)

            def do_POST(self):
                body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
                if self.path == "/upload":
                    head, rest = body.split(b"\r\n\r\n", 1)
                    name = head.split(b'filename="')[1].split(b'"')[0].decode()
                    wled.files[name] = rest[:rest.rindex(b"\r\n--")]
                elif self.path == "/json/state":
                    wled.states.append(json.loads(body))
                self.reply(b"{}")

        self.server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_address[1]}/dreambox.htm"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
