"""Stands in for sigrok-cli: channel 2 carries two frames of 300 lights."""
import sys
out = sys.argv[sys.argv.index('-o') + 1]
want = int(sys.argv[sys.argv.index('--samples') + 1])
one, zero = b'\4' * 19 + b'\0' * 11, b'\4' * 7 + b'\0' * 23
frame = b''.join(one if (v >> k) & 1 else zero
                 for v in bytes(i % 256 for i in range(900)) for k in range(7, -1, -1))
data = b'\0' * 7200 + frame + b'\0' * 7200 + frame + b'\0' * 7200
open(out, 'wb').write(data[:want].ljust(want, b'\0'))
