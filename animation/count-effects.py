"""How WLED's own effects keep time and state, roughly: python3 -I count-effects.py ../wled00/FX.cpp"""
import re,sys
src=open(sys.argv[1]).read()
src=re.sub(r'/\*.*?\*/','',re.sub(r'//[^\n]*','',src),flags=re.S)
fn={}
for m in re.finditer(r'^(?:static\s+|inline\s+)*(?:void|\w+|uint8_t|int|bool|unsigned|uint32_t|CRGB|static void)\s+(\w+)\s*\(([^)]*)\)\s*\{',src,re.M):
    i=m.end();d=1
    while d and i<len(src):
        d+= {'{':1,'}':-1}.get(src[i],0); i+=1
    fn[m.group(1)]=src[m.end():i]
effs=re.findall(r'addEffect\(\s*(\w+)\s*,\s*&?(\w+)\s*,',src)
effs=[(a,f) for a,f in effs if f in fn]
def full(f,seen=None):
    seen=seen or set()
    if f in seen or f not in fn: return ''
    seen.add(f); b=fn[f]
    return b+''.join(full(g,seen) for g in set(re.findall(r'\b(\w+)\s*\(',b)) if g in fn)
pats={
 'readback':r'getPixelColor|fade_out|fadeToBlackBy|fadeToSecondaryBy|blur|fadePixelColor|blendPixelColor|addPixelColor|\bmove[XY]?\(',
 'state':r'SEGENV\.(step|aux0|aux1|data|call)|allocateData|SEGMENT\.(step|aux0|aux1|call|data)|\bstatic\s+(?!const)',
 'random':r'random|PRNG',
 'speed*now':r'now\s*\*[^;]*speed|speed[^;]*\*[^;]*now|now\s*/[^;]*speed|beat\w*\([^;]*speed',
 'speed':r'\.speed',
 'fadecall':r'fade_out|fadeToBlackBy|fadeToSecondaryBy|blur\(|blur2D|fadePixelColor',
 'time':r'strip\.now|millis\(\)',
 'framecount':r'SEGENV\.call\b|SEGMENT\.call\b',
 'particle':r'ParticleSystem|PartSys',
 'audio':r'getAudioData|um_data',
 '2donly':r'is2D\(\)',
 'alloc':r'allocateData|initParticle',
 'cstatic':r'\bstatic\s+(?!const|void|inline|uint32_t\s+\w+\()',
}
import collections
rows=[(a,f,{k:bool(re.search(p,full(f))) for k,p in pats.items()},len([l for l in fn[f].splitlines() if l.strip()])) for a,f in effs]
print(len(re.findall(r'addEffect\(',src)),'calls',len(rows),'parsed')
for k in pats: print(k,sum(r[2][k] for r in rows))
pure=[r for r in rows if not r[2]['readback'] and not r[2]['state'] and not r[2]['particle']]
print('no state no readback',len(pure),[r[1] for r in pure])
print('state no readback', sum(r[2]['state'] and not r[2]['readback'] for r in rows))
print('readback', sum(r[2]['readback'] for r in rows))
print('fade but no time ref', [r[1] for r in rows if r[2]['fadecall'] and not r[2]['time']][:80])
print('allocs',sum(r[2]['alloc'] for r in rows))
