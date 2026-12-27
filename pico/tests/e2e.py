"""Drives the whole path: HTTP, the real Worker on Cloudflare's runtime, the
rig's own code built for this computer, and an emulated ESP32 that it resets
and flashes through the chip's own boot loader.

  python3 e2e.py RIG WORKERD QEMU PIOASM IMAGE TEXT

IMAGE is a whole-flash image for the classic ESP32 that prints TEXT when up.
"""
import hashlib, http.client, http.server, json, os, socket, subprocess, sys, tempfile, threading, time

rig, workerd, qemu, pioasm, image = [os.path.abspath(a) for a in sys.argv[1:6]]
expect = sys.argv[6]
here = os.path.dirname(os.path.abspath(__file__))
tmp = tempfile.mkdtemp()
port, uart = 18765, 18766
procs, bad = [], []


def check(name, ok, detail=''):
    print('PASS' if ok else 'FAIL', name, '' if ok else detail, flush=True)
    if not ok: bad.append(name)


def start(*cmd, **kw):
    p = subprocess.Popen(cmd, **{'stdin': subprocess.DEVNULL, 'stdout': open(f'{tmp}/log', 'ab'), 'stderr': subprocess.STDOUT, **kw})
    procs.append(p)
    return p


def listen():
    s = socket.create_server(('127.0.0.1', 0))
    return s, s.getsockname()[1]


class Board:
    """An ESP32 with its reset and boot buttons."""
    def __init__(self):
        self.serial, self.port = listen()
        self.lines, self.lines_port = listen()
        self.chip = self.rig = self.proc = None
        threading.Thread(target=self.buttons, daemon=True).start()
        threading.Thread(target=self.plug, daemon=True).start()

    def buttons(self):
        c, _ = self.lines.accept()
        low = False
        while b := c.recv(1):
            reset, boot = int(b) & 1, int(b) & 2
            if reset and not low and self.proc:
                self.proc.kill(); self.proc.wait(); self.proc = None
            if low and not reset: self.boot(bool(boot))
            low = reset
            c.send(b'.')

    def boot(self, loader):
        strap = ['-global', 'driver=esp32.gpio,property=strap_mode,value=0x0f'] if loader else []
        self.proc = start(qemu, '-M', 'esp32', '-display', 'none', '-monitor', 'none',
                          '-drive', f'file={tmp}/flash.img,if=mtd,format=raw',
                          '-global', 'driver=timer.esp32.timg,property=wdt_disable,value=true',
                          '-nic', 'user,model=open_eth', *strap, '-serial', f'tcp:127.0.0.1:{uart},server=on,wait=on')
        while True:
            try: self.chip = socket.create_connection(('127.0.0.1', uart)); break
            except OSError: time.sleep(.05)
        threading.Thread(target=self.pipe, args=(self.chip, 'rig'), daemon=True).start()

    def plug(self):
        while True:
            self.rig, _ = self.serial.accept()
            threading.Thread(target=self.pipe, args=(self.rig, 'chip'), daemon=True).start()

    def pipe(self, a, to):
        try:
            while d := a.recv(4096):
                try: getattr(self, to).sendall(d)
                except (OSError, AttributeError): pass
        except OSError: pass


class Builds(http.server.BaseHTTPRequestHandler):
    """github.com, which sends the rig on to another host, and that host."""
    files, cut, elsewhere, signature = {}, 0, {}, '?sig=' + 'Ab%2F' * 200
    def do_GET(self):
        host, name = self.headers['Host'], self.path.rpartition('/')[2]
        self.protocol_version = 'HTTP/1.1'
        if host == 'github.com' and self.path == '/shirleyquirk/WLED/releases/download/rig-v1/' + name and name in {**self.files, **self.elsewhere}:
            self.send_response(302)
            self.send_header('Location', self.elsewhere.get(name) or f'https://release-assets.githubusercontent.com/x/{name}{self.signature}')
            self.send_header('Content-Length', '0')
            return self.end_headers()
        d = self.files.get(name.removesuffix(self.signature)) if host == 'release-assets.githubusercontent.com' and self.path.endswith(self.signature) else None
        self.send_response(200 if d else 404)
        self.send_header('Content-Length', str(len(d or b'')))
        self.end_headers()
        self.wfile.write((d or b'')[:Builds.cut or None])
    def log_message(self, *a): pass


def http_(method, path, body=None, key='', headers={}):
    c = http.client.HTTPConnection('127.0.0.1', port, timeout=240)
    c.request(method, path, body, {**headers, **({'Authorization': 'Bearer ' + key} if key else {})})
    r = c.getresponse()
    return r.status, r.read()


def rpc(method, params=None, id=1, **kw):
    return http_('POST', '/mcp', json.dumps({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params or {}}), key, **kw)


def tool(name, **args):
    status, body = rpc('tools/call', {'name': name, 'arguments': args})
    r = json.loads(body)['result']
    text = r['content'][0]['text']
    return not r['isError'], text if r['isError'] else json.loads(text)


def until(what, seconds=15):
    end = time.time() + seconds
    while time.time() < end:
        if what(): return True
        time.sleep(.1)
    return False


try:
    data = open(image, 'rb').read()
    sha = hashlib.sha256(data).hexdigest()
    other = bytearray(data); other[0x100c] = 9
    Builds.files = {'good.bin': data, 's3.bin': bytes(other), 'app.bin': data[0x10000:]}
    Builds.elsewhere = {'evil.bin': 'https://example.com/x', 'evil2.bin': 'https://evilgithubusercontent.com/x', 'evil3.bin': 'https://a.githubusercontent.com:81/x',
                        'plain.bin': 'http://release-assets.githubusercontent.com/x', 'long.bin': 'https://a.githubusercontent.com/' + 'x' * 3000}
    web = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Builds)
    threading.Thread(target=web.serve_forever, daemon=True).start()
    open(f'{tmp}/flash.img', 'wb').write(b'\xff' * 0x400000)
    board = Board()
    env = {**os.environ, 'RIG_SETTINGS': f'{tmp}/settings', 'RELAY_PORT': str(port), 'GITHUB_PORT': str(web.server_port),
           'BOARD_PORT': str(board.port), 'LINES_PORT': str(board.lines_port), 'CAPTURE_FILE': f'{tmp}/words'}

    # Setting up, as a person would over USB
    console = open(f'{tmp}/console', 'wb')
    said = lambda: open(f'{tmp}/console', errors='replace').read()
    rp = start(rig, stdin=subprocess.PIPE, stdout=console, env=env)
    def say(s): rp.stdin.write(s.encode() + b'\r'); rp.stdin.flush(); time.sleep(.3)
    say('status'); check('starts with nothing set', 'WiFi not set, keys not made, relay not set' in said(), said())
    say('keys')
    out = said().split()
    key = out[out.index('again:') + 1]
    hashes = dict(w.split('=') for w in out if 'KEY_SHA256=' in w)
    check('keys and hashes agree', hashlib.sha256(key.encode()).hexdigest() == hashes['CLAUDE_KEY_SHA256'])
    say('wifi'); say('guests'); say('correct horse')
    check('the password is not shown', 'guests' in said() and 'horse' not in said())
    say('relay https://x/'); check('a bad address is refused', 'only the name' in said())
    raw = open(f'{tmp}/settings', 'rb').read()
    rig_key = raw[-65:-1].decode()
    check("the rig's key is not shown", rig_key not in said())

    start(workerd, 'serve', '--experimental', f'{here}/relay.capnp', env=hashes)
    until(lambda: socket.socket().connect_ex(('127.0.0.1', port)) == 0)
    check('rig away: 503', rpc('ping')[0] == 503)
    say('relay rig.example.workers.dev')
    check('rig connects', until(lambda: rpc('ping')[0] == 200), said())

    # Who gets in
    check('no key: 401', http_('POST', '/mcp', '{}')[0] == 401)
    check('no key, any path: 401 and nothing said', http_('GET', '/')[:2] == (401, b''))
    check('wrong key: 401', http_('POST', '/mcp', '{}', 'f' * 64)[0] == 401)
    check("the rig's key doesn't open Claude's door", http_('POST', '/mcp', '{}', rig_key)[0] == 401)
    check("Claude's key doesn't open the rig's door", http_('GET', '/rig', key=key)[0] == 401)
    check('the hash is not a key', http_('POST', '/mcp', '{}', hashes['CLAUDE_KEY_SHA256'])[0] == 401)
    check('another site: 403', rpc('ping', headers={'Origin': 'https://example.com'})[0] == 403)
    check('GET: 405', http_('GET', '/mcp', key=key)[0] == 405)
    check('huge body: 413', http_('POST', '/mcp', 'x' * 9000, key)[0] == 413)

    # The protocol
    for text in '{oops', '[]', '{}', '"x"', '{"id":1}', '{"jsonrpc":"2.0","id":{},"method":"ping"}', '{"id":1,"method":"ping"}x':
        check(f'400 for {text}', http_('POST', '/mcp', text, key)[0] == 400)
    for v, want in ('2025-06-18', '2025-06-18'), ('1999-01-01', '2025-11-25'):
        check(f'initialize {v}', json.loads(rpc('initialize', {'protocolVersion': v, 'capabilities': {'x': {}}})[1])['result']['protocolVersion'] == want)
    check('a newer client is told to fall back',
          rpc('tools/list', {'_meta': {'io.modelcontextprotocol/protocolVersion': '2026-07-28'}})[0] == 400)
    check('notification: 202', http_('POST', '/mcp', '{"jsonrpc":"2.0","method":"notifications/initialized"}', key) == (202, b''))
    check('four tools', len(json.loads(rpc('tools/list')[1])['result']['tools']) == 4)
    check('unknown tool', 'error' in json.loads(rpc('tools/call', {'name': 'shell'})[1]))
    check('unknown method', 'error' in json.loads(rpc('resources/list')[1]))
    check('text ids come back', json.loads(rpc('ping', id='a"\\b\u00e9')[1])['id'] == 'a"\\b\u00e9')
    check('a full-size request', rpc('ping', {'x': 'y' * 8000})[0] == 200)

    # What it refuses
    ok, r = tool('list_boards')
    check('boards listed', ok and [b['powered'] for b in r['boards']] == [True] + [False] * 4 and r['busy'] == '', r)
    f = dict(board=0, build='rig-v1/good.bin', sha256=sha, part='full')
    for name, change in {'path in a build name': {'build': '../good.bin'}, 'way up in a file name': {'build': 'rig-v1/../good.bin'}, 'no tag': {'build': 'good.bin'}, 'two folders': {'build': 'rig-v1/a/good.bin'}, 'line break in a build name': {'build': 'rig-v1/a\r\nb'},
                         'long build name': {'build': 'rig-v1/' + 'a' * 101}, 'no such build': {'build': 'rig-v1/none.bin'}, **{'sent to ' + n: {'build': 'rig-v1/' + n} for n in Builds.elsewhere},
                         'wrong hash': {'sha256': '0' * 64}, 'no such board': {'board': 5}, 'negative board': {'board': -1},
                         'other chip': {'build': 'rig-v1/s3.bin', 'sha256': hashlib.sha256(other).hexdigest()},
                         'silent board': {'board': 3}, 'not an app': {'part': 'app'},
                         'unknown part': {'part': 'boot'}, 'extra argument': {'port': '/dev/sda'},
                         'argument of another tool': {'show': 3}, 'wrong type': {'board': '0'}}.items():
        ok, r = tool('flash', **{**f, **change})
        check('refused: ' + name, not ok and open(f'{tmp}/flash.img', 'rb').read(0x2000) == b'\xff' * 0x2000, r)
    check('refused: 61 seconds', not tool('serial', board=0, seconds=61)[0])
    check('refused: missing board', not tool('serial')[0])

    # A real flash, through the emulated chip's own loader
    result = []
    t = threading.Thread(target=lambda: result.append(tool('flash', **f)))
    t.start(); time.sleep(3)
    ok, r = tool('list_boards')
    check('answers while flashing', ok and r['busy'] == 'flash', r)
    ok, r = tool('serial', board=0)
    check('one job at a time', not ok and 'busy' in r, r)
    t.join()
    ok, r = result[0]
    check('flashed and verified', ok and r['verified'] and r['chip'] == 'esp32', r)
    check('flash holds the image', open(f'{tmp}/flash.img', 'rb').read(len(data)) == data)
    ok, r = tool('serial', board=0, seconds=60, reset=True, until=expect)
    check('the firmware starts and its log is read', ok and r['found'] and 'ets Jul' in r['text'], r)

    # The LED signal, as the real capture program would time it
    subprocess.check_call([sys.executable, f'{here}/capture_sim.py', pioasm, f'{tmp}/words'])
    ok, r = tool('capture_leds', input=1, milliseconds=20, show=300)
    check('a whole frame of 300 lights', ok and r['frames'][0] == {'bytes': 900, 'strayBits': 0} and
          bytes.fromhex(r['first'].replace(' ', '')) == bytes(i % 256 for i in range(900)), str(r)[:900])
    near = lambda k, ns: r['ns'][k][0] >= ns - 16 and r['ns'][k][1] <= ns + 16
    check('its timing to 16 ns', near('zeroHigh', 300) and near('oneHigh', 800) and near('bit', 1250) and not r['badPulses'], r['ns'])
    ok, r = tool('capture_leds', milliseconds=20)
    check('a quiet input', ok and r['input'] == 0 and r['frames'] == [] and not r['high'], r)
    ok, r = tool('capture_leds', input=2, milliseconds=20)
    check('one stuck high', ok and r['pulses'] == 0 and r['high'], r)
    check('refused: no such input', not tool('capture_leds', input=3)[0])

    # Losing things
    Builds.cut = 200_000
    ok, r = tool('flash', **f)
    check('a download that stops leaves the board alone', not ok and open(f'{tmp}/flash.img', 'rb').read(len(data)) == data, r)
    result.clear()
    t = threading.Thread(target=lambda: result.append(rpc('tools/call', {'name': 'serial', 'arguments': {'board': 0, 'seconds': 30}})[0]))
    t.start(); time.sleep(1); rp.kill(); rp.wait(); t.join(20)
    check('rig lost in the middle: 503 at once', result == [503], result)
    board.__init__()
    env.update(BOARD_PORT=str(board.port), LINES_PORT=str(board.lines_port))
    start(rig, stdin=subprocess.PIPE, stdout=console, env=env)
    check('it remembers its settings and comes back', until(lambda: rpc('ping')[0] == 200))
    logs = open(f'{tmp}/log', errors='replace').read()
    check('keys are in no log', key not in logs and rig_key not in logs + said())
finally:
    for p in procs: p.kill()
print('\n%d failed' % len(bad))
sys.exit(bool(bad))
