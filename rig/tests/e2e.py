"""Drives the real server over HTTP, against an emulated ESP32.

  python3 e2e.py RIG QEMU ESPTOOL IMAGE TEXT

IMAGE is a whole-flash image for the classic ESP32 that prints TEXT once it is
up. It is flashed through the ESP32's own ROM loader, then started. Needs socat.
"""
import hashlib, http.client, json, os, subprocess, sys, tempfile, threading, time

rig, qemu, esptool, image, expect = [os.path.abspath(a) for a in sys.argv[1:5]] + [sys.argv[5]]
here = os.path.dirname(os.path.abspath(__file__))
tmp = tempfile.mkdtemp()
tty, port, uart = f'{tmp}/tty', 18765, 18766
procs, bad = [], []


def check(name, ok, detail=''):
    print('PASS' if ok else 'FAIL', name, '' if ok else detail)
    if not ok: bad.append(name)


def start(*cmd):
    p = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=open(f'{tmp}/log', 'ab'), stderr=subprocess.STDOUT)
    procs.append(p)
    return p


def esp32(download):
    strap = ['-global', 'driver=esp32.gpio,property=strap_mode,value=0x0f'] if download else []
    p = [start(qemu, '-M', 'esp32', '-display', 'none', '-monitor', 'none',
               '-drive', f'file={tmp}/flash.img,if=mtd,format=raw',
               '-global', 'driver=timer.esp32.timg,property=wdt_disable,value=true',
               '-nic', 'user,model=open_eth', *strap,
               '-serial', f'tcp:127.0.0.1:{uart},server=on,wait=on')]
    time.sleep(1)
    p.append(start('socat', f'pty,raw,echo=0,link={tty}', f'tcp:127.0.0.1:{uart}'))
    time.sleep(.5)
    return p


def stop(ps):
    for p in reversed(ps): p.kill(); p.wait()


def http_(method, path, body=None, key='', headers={}):
    c = http.client.HTTPConnection('127.0.0.1', port, timeout=240)
    h = dict(headers)
    if key: h['Authorization'] = 'Bearer ' + key
    c.request(method, path, body, h)
    r = c.getresponse()
    return r.status, r.read()


def rpc(method, params=None, **kw):
    return http_('POST', '/mcp', json.dumps({'jsonrpc': '2.0', 'id': 1, 'method': method, 'params': params or {}}), key, **kw)


def tool(name, **args):
    status, body = rpc('tools/call', {'name': name, 'arguments': args})
    r = json.loads(body)['result']
    text = r['content'][0]['text']
    return not r['isError'], text if r['isError'] else json.loads(text)


try:
    out = subprocess.check_output([rig, 'key'], text=True).split()
    key, digest = out[out.index('again):') + 1], out[-1].strip('"')
    os.mkdir(f'{tmp}/web')
    data = open(image, 'rb').read()
    sha = hashlib.sha256(data).hexdigest()
    open(f'{tmp}/web/good.bin', 'wb').write(data)
    other = bytearray(data); other[0x100c] = 9
    open(f'{tmp}/web/s3.bin', 'wb').write(other)
    open(f'{tmp}/flash.img', 'wb').write(b'\xff' * 0x400000)
    py = sys.executable
    json.dump({'port': port, 'keySha256': digest, 'dir': f'{tmp}/state', 'buildUrl': 'https://example.invalid/',
               'esptool': [esptool], 'sigrok': [py, f'{here}/fake_sigrok.py'],
               'curl': [py, f'{here}/fake_curl.py', f'{tmp}/web'], 'baud': 115200,
               'boards': {'emu': {'chip': 'esp32', 'port': tty, 'autoReset': False},
                          'gone': {'chip': 'esp32', 'port': f'{tmp}/none'}}}, open(f'{tmp}/rig.json', 'w'))
    start(rig, 'serve', f'{tmp}/rig.json')
    time.sleep(.5)

    # Who gets in
    check('no key: 401', http_('POST', '/mcp', '{}')[0] == 401)
    check('no key, any path: 401 and nothing said', http_('GET', '/')[:2] == (401, b''))
    check('wrong key: 401', http_('POST', '/mcp', '{}', 'f' * 64)[0] == 401)
    check('the hash is not a key', http_('POST', '/mcp', '{}', digest)[0] == 401)
    check('another site: 403', rpc('ping', headers={'Origin': 'https://example.com'})[0] == 403)
    check('GET: 405', http_('GET', '/mcp', key=key)[0] == 405)
    check('not JSON: 400', http_('POST', '/mcp', '{oops', key)[0] == 400)
    check('huge body refused', http_('POST', '/mcp', 'x' * 70000, key)[0] == 413)

    # The protocol
    for v, want in ('2025-06-18', '2025-06-18'), ('1999-01-01', '2025-11-25'):
        check(f'initialize {v}', json.loads(rpc('initialize', {'protocolVersion': v})[1])['result']['protocolVersion'] == want)
    check('a newer client is told to fall back',
          rpc('tools/list', {'_meta': {'io.modelcontextprotocol/protocolVersion': '2026-07-28'}})[0] == 400)
    check('notification: 202', http_('POST', '/mcp', '{"jsonrpc":"2.0","method":"notifications/initialized"}', key)[0] == 202)
    check('four tools', len(json.loads(rpc('tools/list')[1])['result']['tools']) == 4)
    check('unknown tool', 'error' in json.loads(rpc('tools/call', {'name': 'shell'})[1]))

    # What it refuses
    p = esp32(download=True)
    ok, r = tool('list_boards')
    check('boards listed', ok and r['boards']['emu']['connected'] and not r['boards']['gone']['connected'], r)
    f = dict(board='emu', build='good.bin', sha256=sha, part='full')
    for name, change in {'path in a build name': {'build': '../good.bin'}, 'option as a build name': {'build': '-o'},
                         'wrong hash': {'sha256': '0' * 64}, 'unknown board': {'board': 'tree'},
                         'other chip': {'build': 's3.bin', 'sha256': hashlib.sha256(other).hexdigest()},
                         'unknown part': {'part': 'boot'}, 'extra argument': {'port': '/dev/sda'},
                         'wrong type': {'board': 7}}.items():
        ok, r = tool('flash', **{**f, **change})
        check('refused: ' + name, not ok, r)
    check('refused: 61 seconds', not tool('serial', board='emu', seconds=61)[0])
    check('refused: channel 8', not tool('capture_leds', channels=[8])[0])
    check('refused: missing board', not tool('serial', board='gone')[0])

    # A real flash, through the emulated chip's ROM loader
    result = []
    t = threading.Thread(target=lambda: result.append(tool('flash', **f)))
    t.start(); time.sleep(3)
    ok, r = tool('list_boards')
    check('answers while flashing', ok and r['busy'] == 'flash emu', r)
    ok, r = tool('serial', board='emu')
    check('one job at a time', not ok and 'busy' in r, r)
    t.join()
    ok, r = result[0]
    check('flashed and verified', ok and r['verified'], r)
    stop(p)
    flash = open(f'{tmp}/flash.img', 'rb').read(len(data))
    check('flash holds the image', flash == data)

    p = esp32(download=False)
    ok, r = tool('serial', board='emu', seconds=60, until=expect)
    check('the firmware starts and its log is read', ok and r['found'], r)
    stop(p)
    ok, r = tool('serial', board='emu', seconds=1)
    check('unplugged board gives an error', not ok, r)

    ok, r = tool('capture_leds', channels=[2, 3], milliseconds=15, show=2)
    fr = r['channels']['2']['frames'] if ok else []
    check('a frame cut off by the end is left out', ok and len(fr) == 1 and fr[0]['lights'] == 300, r)
    ok, r = tool('capture_leds', channels=[2], milliseconds=50, show=2)
    fr = r['channels']['2']['frames'] if ok else []
    check('... and both in a longer one', [x['lights'] for x in fr] == [300, 300] and fr[0]['first'] == '000102 030405', r)

    log = open(f'{tmp}/state/jobs.jsonl').read()
    check('jobs logged, key never', sha in log and key not in log + open(f'{tmp}/log', errors='replace').read())
    r = subprocess.run([rig, 'stdio', f'{tmp}/rig.json'], input='{"jsonrpc":"2.0","id":1,"method":"ping"}\n', capture_output=True, text=True)
    check('stdio answers', json.loads(r.stdout)['result'] == {})
finally:
    stop(procs)
print('\n%d failed' % len(bad))
sys.exit(bool(bad))
