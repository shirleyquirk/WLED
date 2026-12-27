"""Checks error handling and the log that survives a crash.  check.py BUILD"""
import os, re, socket, struct, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..'))
from emulator import Board
bad, got = [], []


def check(name, ok):
    print('PASS' if ok else 'FAIL', name)
    if not ok: bad.append(name)


s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(('127.0.0.1', 17868)); s.settimeout(.2)
with Board(sys.argv[1]) as b:
    end = time.time() + 60
    while time.time() < end and 'DONE' not in b.log():
        try: got.append(struct.unpack('<IIiB51s', s.recv(100)))
        except TimeoutError: pass
    log = b.log()
print('\n'.join(l for l in log.splitlines() if re.match(r'==|kept|[123] ', l)))
check('two tasks raising at once give no wrong results', 'WRONG RESULTS 0' in log)
check('errors as values: 1000 good, 1000 bad, no memory used', re.search(r'3 Result: good 10000 bad 1000, heap blocks before (\d+) after \1\b', log))
check('a bad index restarts the board', 'STILL RUNNING' not in log and '== boot 2' in log)
check('the last words before each crash are kept', 'about to index past the end' in log and 'allocation failed' in log)
seq = [g[0] for g in got]
check(f'{len(seq)} log records arrive over the network, none missing', len(seq) > 200 and len(set(seq)) == seq[-1] - seq[0] + 1)
sys.exit(bool(bad))
