#!/usr/bin/env python3
"""Fails when a build uses noticeably more flash, memory or time than the committed budget.

  budget.py <build dir> budget.json            compare; exit 1 if anything grew past its allowance
  budget.py <build dir> budget.json --update   record the new numbers; commit the file and say why

The numbers come from the image, the ELF and one run in the emulator that counts instructions, so they
repeat exactly. budget.json is the history: `git log -p budget.json` shows what every change cost.
"""
import json, os, re, subprocess, sys
from emulator import Board, CRASHED
# name: (allowed change in %, True if more is better)
METRICS = {'flash_bytes': (1, False), 'static_ram_bytes': (2, False), 'free_heap_bytes': (2, True), 'frame_instructions': (3, False)}

def measure(build):
    data, bss = map(int, subprocess.check_output(['size', f'{build}/app.elf'], text=True).splitlines()[1].split()[1:3])
    with Board(build, counted=True) as b:
        b.wait('READY', *CRASHED)
        text = b.log()
    bench, ready = re.search(r'BENCH nim=(\d+)', text), re.search(r'READY heap (\d+)', text)
    if not bench or not ready: sys.exit('The firmware did not start:\n' + text[-1500:])
    return {'flash_bytes': os.path.getsize(f'{build}/app.bin'), 'static_ram_bytes': data + bss,
            'free_heap_bytes': int(ready[1]), 'frame_instructions': int(bench[1])}

def main():
    build, path = sys.argv[1:3]
    now = measure(build)
    if '--update' in sys.argv:
        with open(path, 'w') as f: json.dump(now, f, indent=2); f.write('\n')
        print('Recorded', now); return
    with open(path) as f: was = json.load(f)
    failed = False
    print('| | budget | now | change | |\n|---|---|---|---|---|')
    for k, (allow, more_is_better) in METRICS.items():
        change = 100 * (now[k] - was[k]) / was[k]
        bad = (-change if more_is_better else change) > allow
        failed |= bad
        print(f'| {k} | {was[k]:,} | {now[k]:,} | {change:+.1f}% | {"OVER" if bad else "ok"} |')
    if failed: sys.exit('\nOver budget. Fix it, or run with --update and explain the cost in the commit.')

if __name__ == '__main__': main()
