"""Checks the proof firmware in the emulator: HTTP, JSON, DDP and 150 malformed requests.  check.py BUILD"""
import json, os, socket, struct, sys, time, urllib.error, urllib.request
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
from emulator import Board, CRASHED
port, bad = 18080, []
opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def http(path, data=None):
    return json.loads(opener.open(urllib.request.Request(f'http://127.0.0.1:{port}{path}', data=data), timeout=5).read())


def check(name, ok):
    print('PASS' if ok else 'FAIL', name)
    if not ok: bad.append(name)


with Board(sys.argv[1], net=f',hostfwd=tcp:127.0.0.1:{port}-:80,hostfwd=udp:127.0.0.1:{port}-:4048') as b:
    check('starts', b.wait('READY', *CRASHED) and 'READY' in b.log())
    check('the effect matches the C++ one', 'identical=true' in b.log())
    print(http('/json/info'))
    a = http('/json/live'); time.sleep(.3)
    check('effect animates', a != http('/json/live') and len(set(a)) > 20)
    http('/json/state', b'{"col":[16,32,48]}'); time.sleep(.2)
    check('JSON sets a colour', http('/json/live') == [0x102030] * 300)
    lights = [(i * 8, 255 - i * 8, i) for i in range(30)]
    data = bytes(v for light in lights for v in light)
    socket.socket(socket.AF_INET, socket.SOCK_DGRAM).sendto(struct.pack('>BBBBIH', 0x41, 1, 0x0b, 1, 0, len(data)) + data, ('127.0.0.1', port))
    time.sleep(.3)
    check('DDP sets 30 lights', http('/json/live')[:30] == [r << 16 | g << 8 | c for r, g, c in lights])
    refused, heap = 0, []
    for i in range(300):
        try: http('/json/state', b'{"col":[oops' if i % 2 else b'{"col":[16,32,48],"x":{"y":[1,2,3]}}')
        except urllib.error.HTTPError as e: refused += e.code == 400
        if i in (20, 299): heap.append(http('/json/info')['freeheap'])
    check('150 malformed requests refused', refused == 150)
    check(f'no memory lost: {heap}', heap[1] > heap[0] - 2000)
    time.sleep(2.6)
    check('goes back to the colour when DDP stops', http('/json/live') == [0x102030] * 300)
    check('no crash', not any(w in b.log() for w in CRASHED) and b.log().count('rst:') == 1)
sys.exit(bool(bad))
