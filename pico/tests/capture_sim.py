"""Runs the real capture program, as pioasm assembled it, against a made-up LED
signal, one 8 ns cycle at a time, and writes the words it would capture.

  python3 capture_sim.py PIOASM OUT      frames of 300 lights, the first cut short
"""
import subprocess, sys, os

CYCLE = 8
here = os.path.dirname(os.path.abspath(__file__))


def signal(frames, t0h=300, t1h=800, bit=1250, latch=300_000):
    """Yields (level, nanoseconds)."""
    for data in frames:
        for b in data:
            for k in range(7, -1, -1):
                h = t1h if b >> k & 1 else t0h
                yield 1, h
                yield 0, bit - h
        yield 0, latch


def run(code, wrap_target, wrap, levels):
    """The few instructions the program uses. levels has one entry per cycle."""
    M = 0xFFFFFFFF
    pc = x = y = isr = 0
    out, t, n = [], 0, len(levels)
    while t < n:
        op = code[pc]
        kind, delay, arg = op >> 13, op >> 8 & 31, op & 255
        after = wrap_target if pc == wrap else pc + 1
        if kind == 0:                                   # jmp
            cond, to = arg >> 5, arg & 31
            if cond == 0: go = True
            elif cond == 2: go = x != 0; x = x - 1 & M
            elif cond == 4: go = y != 0; y = y - 1 & M
            elif cond == 6: go = levels[t] == 1
            else: raise NotImplementedError(cond)
            if go: after = to
        elif kind == 1:                                 # wait 1 pin 0
            assert arg == 0b10100000
            if not levels[t]: t += 1; continue
        elif kind == 2:                                 # in x/y, n
            v, bits = {1: x, 2: y}[arg >> 5], arg & 31 or 32
            isr = (isr << bits | v & (1 << bits) - 1) & M
            if arg >> 5 == 2: out.append(isr ^ M)       # autopush; the driver inverts
        elif kind == 5:                                 # mov x/y, ~null
            assert arg & 31 == 0b01011
            if arg >> 5 == 1: x = M
            else: y = M
        elif kind == 7:                                 # set y, n
            assert arg >> 5 == 2
            y = arg & 31
        else: raise NotImplementedError(kind)
        pc = after
        t += 1 + delay
    return out


def program(pioasm):
    text = subprocess.check_output([pioasm, '-o', 'python', f'{here}/../board/capture.pio'], text=True)
    h = subprocess.check_output([pioasm, '-o', 'hex', f'{here}/../board/capture.pio'], text=True).split()
    c = subprocess.check_output([pioasm, '-o', 'c-sdk', f'{here}/../board/capture.pio'], text=True)
    get = lambda k: int(next(l for l in c.splitlines() if l.startswith(f'#define capture_{k} ')).split()[-1])
    return [int(w, 16) for w in h], get('wrap_target'), get('wrap')


def capture(pioasm, frames, skip_ns=0, **kw):
    levels, t, edge = bytearray(), 0, 0
    for level, ns in signal(frames, **kw):
        t += ns
        n = (t + CYCLE - 1) // CYCLE
        levels += bytes([level]) * (n - edge)
        edge = n
    return run(*program(pioasm), levels[skip_ns // CYCLE:])


if __name__ == '__main__':
    import array
    data = bytes(i % 256 for i in range(900))
    words = capture(sys.argv[1], [data[:90], data, data], skip_ns=100_000)
    array.array('I', words[:7300]).tofile(open(sys.argv[2], 'wb'))
