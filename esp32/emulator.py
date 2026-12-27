"""Runs a build in Espressif's emulator. QEMU names the program, qemu-system-xtensa unless set.

  emulator.py BUILD --join        only write BUILD/full.bin, the whole flash up to the end of the program
  emulator.py BUILD WORD...       run until one of the words is printed (or it crashes) and show the log
"""
import os, subprocess, sys, tempfile, time
QEMU = os.environ.get('QEMU', 'qemu-system-xtensa')
CRASHED = 'Guru Meditation', 'abort()'


def join(build):
    flash = bytearray()
    for at, part in (0x1000, 'bootloader/bootloader.bin'), (0x8000, 'partition_table/partition-table.bin'), (0x10000, 'app.bin'):
        flash = flash.ljust(at, b'\xff')
        with open(f'{build}/{part}', 'rb') as f: flash += f.read()
    return bytes(flash)


class Board:
    """with Board(build) as b: b.wait('READY'); b.log()"""
    def __init__(self, build, counted=False, net=''):
        self.tmp = tempfile.TemporaryDirectory()
        image, self.uart = f'{self.tmp.name}/flash.img', f'{self.tmp.name}/uart.log'
        with open(image, 'wb') as f: f.write(join(build).ljust(0x400000, b'\xff'))
        open(self.uart, 'w').close()
        self.p = subprocess.Popen([QEMU, '-M', 'esp32', '-display', 'none', '-monitor', 'none',
            *(['-icount', 'shift=2'] if counted else []),       # the cycle counter then counts instructions
            '-drive', f'file={image},if=mtd,format=raw', '-global', 'driver=timer.esp32.timg,property=wdt_disable,value=true',
            '-nic', 'user,model=open_eth' + net, '-serial', f'file:{self.uart}'], stdin=subprocess.DEVNULL)

    def __enter__(self): return self
    def __exit__(self, *_): self.p.kill(); self.p.wait(); self.tmp.cleanup()

    def log(self):
        with open(self.uart, errors='replace') as f: return f.read()

    def wait(self, *words, seconds=60):
        end = time.time() + seconds
        while time.time() < end:
            if any(w in self.log() for w in words): return True
            time.sleep(.2)
        return False


if __name__ == '__main__':
    build, *words = sys.argv[1:]
    if words == ['--join']:
        with open(f'{build}/full.bin', 'wb') as f: f.write(join(build))
    else:
        with Board(build, counted=True) as b:
            ok = b.wait(*words, *CRASHED) and any(w in b.log() for w in words)
            print(b.log())
        sys.exit(not ok)
