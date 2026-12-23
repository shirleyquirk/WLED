"""Where does the time go? Every source, both ways round the tree, on a processor
slowed to a quarter, which is something like a phone. Nothing here can fail.

    python3 speed.py ../../source/index.html [over] [round]

Each line: frames a second (25 is all it asks for), ms of work in a frame, and the
busiest functions, in % of the time. '(program)' is the browser drawing."""
import os
import sys

from fake_wled import Wled
from playwright.sync_api import sync_playwright
from collections import Counter
W=Wled(sys.argv[1]);S="(a)=>{r=document.getElementById(a[0]);r.value=a[1];for(const t of ['input','change'])r.dispatchEvent(new Event(t))}"
C_=os.path.join(os.path.dirname(os.path.abspath(__file__)),'clips','')
with sync_playwright() as p:
    b=p.chromium.launch();g=b.new_page(viewport={'width':390,'height':844},device_scale_factor=3);g.route('https://**',lambda r:r.abort())
    g.add_init_script("window.T=[];window.B=[];const si=window.setInterval;window.setInterval=(f,ms)=>si(ms===40?()=>{const t=performance.now();f();T.push(performance.now()-t);B.push(t)}:f,ms)")
    g.goto(W.url);g.wait_for_selector('#wound[aria-pressed=true]');c=g.context.new_cdp_session(g);c.send('Profiler.enable');c.send('Emulation.setCPUThrottlingRate',{'rate':4})
    def m(n,ms=2500):
        g.evaluate('T.length=B.length=0');c.send('Profiler.start');g.wait_for_timeout(ms);r=c.send('Profiler.stop')['profile']
        t=g.evaluate("[(B.length-1)/(B[B.length-1]-B[0])*1000,T.sort((a,b)=>a-b)[T.length>>1]]")
        n_={x['id']:x['callFrame'] for x in r['nodes']};C=Counter()
        for i,d in zip(r['samples'],r['timeDeltas']):C[n_[i]['functionName'].rsplit('_',1)[0] or '(anon)']+=d
        T=sum(r['timeDeltas']);print(f'{n:36}{t[0]:5.0f}/s {t[1]:6.1f} ms ',' '.join(f'{k} {100*v/T:.0f}' for k,v in C.most_common(8)),flush=True)
    how=sys.argv[2:] or ['over','round']
    for src in ('fire','sea','clock.mp4','takedown.mp4','ball.gif'):
      for h in how:
        g.click('#'+h)
        if '.' in src: g.set_input_files('#file',C_+src);g.wait_for_timeout(1500)
        else: g.click('#'+src);m(f'{src} {h} learning',1500);g.wait_for_function("!document.getElementById('say').textContent.startsWith('Watching.')",timeout=60000)
        for mix in ('0','50','100'):
            g.evaluate(S,['mix',mix]);g.wait_for_timeout(300);m(f'{src} {h} slider {mix}')
    g.click('#how [value=floyd]');m('  Floyd');g.click('#how [value=time]');m('  over time');g.click('#how [value=none]')
    g.click('#tight');g.wait_for_timeout(1500);m('  squeezed');g.click('#roomy');g.click('#another');m('  palette');g.click('#preview');m('  firmware preview')
