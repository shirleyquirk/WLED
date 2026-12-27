"""Runs the built bench in the emulator and prints its counts. run.sh calls it: run.py <build> <qemu>"""
import subprocess,sys,time
b,Q=sys.argv[1:3]; f=bytearray(b'\xff'*0x400000)
for o,n in((0x1000,'bootloader/bootloader.bin'),(0x8000,'partition_table/partition-table.bin'),(0x10000,'animbench.bin')):
    d=open(f'{b}/{n}','rb').read(); f[o:o+len(d)]=d
open(b+'/flash.img','wb').write(f); open(b+'/uart.log','w').close()
p=subprocess.Popen([Q,'-M','esp32','-display','none','-monitor','none','-drive',f'file={b}/flash.img,if=mtd,format=raw','-global','driver=timer.esp32.timg,property=wdt_disable,value=true','-serial',f'file:{b}/uart.log','-icount','shift=2'],stdin=subprocess.DEVNULL)
t=time.time()
try:
    s=''
    while 'BENCH done' not in s and 'Guru' not in s and 'rst:' not in s[400:] and time.time()-t<55: time.sleep(.5); s=open(b+'/uart.log',errors='replace').read()
    print('\n'.join(l for l in s.splitlines() if 'BENCH' in l) or s[-1500:])
finally: p.kill()
