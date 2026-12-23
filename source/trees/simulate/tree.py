"""Makes a pretend tree, for testing the survey where the truth is known.

  python3 tree.py SEED OUT [ANGLE] [dots] [room] [shake]

Three strings in any order, some reversed, with loose ends down the trunk, on an
uneven cone. Writes OUT.npz (where every light really is) and either a video of
it blinking, OUT_ANGLE.webm, or with `dots` just what would be read from one.
`room` leaves the lights on, `shake` wobbles the camera. Needs numpy, scipy and
ffmpeg. It has no baubles or real branches: see NOTES.md for what that hid.
"""
import numpy as np,subprocess,sys,json
seed=int(sys.argv[1]);out=sys.argv[2];view=float(sys.argv[3]) if len(sys.argv)>3 and sys.argv[3].lstrip('-').isdigit() else 0;lit_room='room' in sys.argv;shake=1.5 if 'shake' in sys.argv else .3
rng=np.random.default_rng(seed)
W,H=720,1280;S=.01667;N=300
hand=rng.choice([-1,1])
order=list(rng.permutation(3));rev=[bool(rng.integers(2)) for _ in range(3)];dang=[int(rng.integers(8,70)) for _ in range(3)]
# spiral from the tip down: arc length s -> turn, height
R=lambda h:.03+.55*h**1.05
total=sum(N-d for d in dang)
def path(slack):
    h,th=0.02,rng.uniform(0,6.28);P=[];ph=rng.uniform(0,6,4)
    pitch=slack
    while len(P)<total:
        P.append((h,th));r=R(h);p=pitch*(.75+.5*h)*(1+.12*np.sin(th*1.0+ph[0])+.08*np.sin(th*.37+ph[1]))
        dth=S/np.hypot(r,p/6.283);th+=dth;h+=p/6.283*dth+.0
    return np.array(P)
lo,hi=.02,.3
for _ in range(30):
    m=(lo+hi)/2;st=rng.bit_generator.state;P=path(m);rng.bit_generator.state=st
    if P[-1,0]>1.0:hi=m
    else:lo=m
P=path(m)
h,th=P.T;th=hand*th;r=R(h)*(1+.05*np.sin(3*th+1))+rng.normal(0,.006,total)
XYZ=np.stack([r*np.sin(th),h,r*np.cos(th)],1)
pos=np.zeros((900,3));on=np.zeros(900,bool);angle=np.zeros(900);k=0
for s in order:
    d=dang[s];n=N-d;seg=XYZ[k:k+n];sa=th[k:k+n];start=seg[0] if False else seg[-1]
    # the spare end goes to the trunk and down (or up): from the lower end of the segment
    tail=[];q=start.copy();c=np.array([.02*rng.normal(),start[1],.02*rng.normal()])
    L=np.linalg.norm(c-start)
    for j in range(d):
        dist=(j+1)*S
        tail.append(start+(c-start)*dist/L if dist<L else c+np.array([0,dist-L,0]))
    full=np.concatenate([seg,np.array(tail).reshape(-1,3)]);o=np.r_[np.ones(n,bool),np.zeros(d,bool)];a=np.r_[sa,np.zeros(d)]
    if rev[s]:full,o,a=full[::-1],o[::-1],a[::-1]
    pos[s*N:s*N+N]=full;on[s*N:s*N+N]=o;angle[s*N:s*N+N]=a;k+=n
np.savez(out+'.npz',pos=pos,on=on,angle=angle);json.dump(dict(order=[int(x) for x in order],rev=rev,dang=dang,hand=int(hand)),open(out+'.json','w'));print(open(out+'.json').read())
v=np.radians(view);Rm=np.array([[np.cos(v),0,-np.sin(v)],[0,1,0],[np.sin(v),0,np.cos(v)]]);p=pos@Rm.T
D=2.2;camh=.35;F=1000 if True else 0
# shadowing: how much needle between the light and the camera
cam=np.array([rng.normal(0,.05),camh,D]);T=np.zeros(900);blk=rng.random(900)<.1
for i in range(900):
    t=np.linspace(0,1,60)[1:];q=p[i]+(cam-p[i])*t[:,None];inside=(np.hypot(q[:,0],q[:,2])<R(np.clip(q[:,1],0,1))*.93)&(q[:,1]>0)&(q[:,1]<1);T[i]=np.exp(-inside.sum()/59*np.linalg.norm(cam-p[i])/.07)*(.08 if blk[i] else 1)*rng.uniform(.5,1)
d=cam-p;roll=.02*rng.normal();x=-(d[:,0])/d[:,2]*F;y=-(d[:,1])/d[:,2]*F
px=W/2+x*np.cos(roll)-y*np.sin(roll);py=H/2+30+x*np.sin(roll)+y*np.cos(roll)
np.savez(out+'_px%d.npz'%view,px=px,py=py,T=T)
if 'dots' in sys.argv:
    see=(T>.12)&(px>0)&(px<W)&(py>0)&(py<H)
    # two lights of the same turn-taking lot on top of each other hide one another
    for l in range(6):
        i=[k for k in range(900) if k%6==l and see[k]]
        for a in i:
            for b in i:
                if a<b and np.hypot(px[a]-px[b],py[a]-py[b])<5: see[b if T[a]>T[b] else a]=False
    with open(out+'_%d.dots'%view,'w') as fo:
        for k in np.where(see)[0]:
            x,y=px[k]+rng.normal(0,1),py[k]+rng.normal(0,1)
            if rng.random()<.01:x,y=rng.uniform(0,W),rng.uniform(0,H)
            fo.write(f'{k} {x} {y} 1\n')
    sys.exit()
def num(l):
    v=l//6;b=bin(v).count('1')&1;return v|b<<8
code=np.array([num(l) for l in range(900)]);lot=np.arange(900)%6
def state(k):
    pr=k//2;return (lot==pr//9)&(((code>>(pr%9))&1)==(k&1))
bg=np.zeros((H,W),np.float32)
if lit_room:
    yy,xx=np.mgrid[0:H,0:W];bg=(35+20*np.sin(xx/90)+15*np.sin(yy/140)+(rng.random((H//8,W//8)).repeat(8,0).repeat(8,1))*25).astype(np.float32)
import scipy.ndimage as nd
cache={}
def img(k):
    if k in cache:return cache[k]
    a=np.zeros((H,W),np.float32)
    if k>=0:
        m=state(k);xi=np.round(px).astype(int);yi=np.round(py).astype(int);ok=m&(xi>2)&(xi<W-3)&(yi>2)&(yi<H-3)
        np.add.at(a,(yi[ok],xi[ok]),T[ok])
    b=nd.gaussian_filter(a,1.6)*2*np.pi*1.6**2*420+nd.gaussian_filter(a,9)*2*np.pi*81*16
    cache[k]=b.astype(np.float32);return cache[k]
ff=subprocess.Popen(['ffmpeg','-v','error','-y','-f','rawvideo','-pix_fmt','gray','-s',f'{W}x{H}','-r','30','-i','-','-c:v','libvpx','-b:v','6M','-deadline','realtime','-cpu-used','8','-threads','2',out+'_%d.webm'%view],stdin=subprocess.PIPE)
# what WLED does: steps of 24 ms, made up for later
t=0;ev=[];clock=0
for rnd in range(4):
    for k in range(-1,108):
        dur=1.1 if k<0 else .16;ev.append((np.ceil(clock/.024)*.024,k));clock+=dur
st=np.array([e[0] for e in ev]);ks=[e[1] for e in ev];t0=rng.uniform(3,17);ex=1.0
def at(t):return ks[max(0,np.searchsorted(st,t,'right')-1)]
for f in range(int(40*30)):
    t=t0+f/30
    a=.5*img(at(t))+.5*img(at(t+.016))
    ex+=.03*((1.25 if at(t)<0 else 1)-ex)
    o=(a+bg)*ex+rng.normal(0,2.5,(H,W)).astype(np.float32)+4
    if shake: o=np.roll(o,(int(round(shake*np.sin(t*1.1))),int(round(shake*np.sin(t*.7)))),(0,1))
    ff.stdin.write(np.clip(o,0,255).astype(np.uint8).tobytes())
ff.stdin.close();ff.wait()
