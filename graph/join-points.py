"""Curves between two points with a heading, and perhaps a curvature, at each: how many walks along the curve it takes to find
one, by Newton's method and by a grid search. Needs numpy."""
import numpy as np, time
# Curve of length 1 from heading 0; heading[s]=integral of curvature; midpoint rule walk of n steps.
N=200
s=(np.arange(N)+.5)/N; e=np.linspace(0,1,N+1)
walks=0
def law(u,tight): return np.sign(u)*tight*np.sqrt(abs(u))+.1*u**3+.9*u
def walk(k):
    global walks; walks+=1
    th=np.concatenate([[0],np.cumsum(k)/N]); m=(th[1:]+th[:-1])/2
    z=np.exp(1j*m).sum()/N
    return z,th[-1]
def wrap(a): return (a+np.pi)%(2*np.pi)-np.pi
def res(c,a,b,tight):
    z,T=walk(law(c[0]+(c[1]-c[0])*s,tight))
    return np.array([wrap(-np.angle(z)-a),T-(b-a)])
def newton(f,c,tol=1e-7,maxit=40):
    r=f(c)
    for it in range(maxit):
        if abs(r).max()<tol: return c,it,True
        J=np.stack([(f(c+h)-r)/1e-5 for h in np.eye(2)*1e-5],1)
        try: d=np.linalg.solve(J,r)
        except np.linalg.LinAlgError: return c,it,False
        t=1.
        while t>1e-3:
            c2=c-t*d; r2=f(c2)
            if np.abs(r2).max()<np.abs(r).max(): break
            t/=2
        else: return c,it,False
        c,r=c2,r2
    return c,maxit,abs(r).max()<tol
def grid(f,w0=10,bounds=10,err=1.):
    cen=np.zeros(2);o=-1;best=(1e9,)
    while best[0]>err and o<6:
        o+=1; w=bounds*10**o if w0/10**o>bounds else w0
        best=min((float(np.degrees(np.hypot(*f(np.array([(j-w)/10**o+cen[0],(k-w)/10**o+cen[1]]))))),j,k) for j in range(2*w+1) for k in range(2*w+1))
        cen=np.array([(best[1]-w)/10**o+cen[0],(best[2]-w)/10**o+cen[1]])
    return cen,best[0],o+1
if __name__=="__main__":
    rng=np.random.default_rng(1)
    for lim in (60,120,170):
      for tight in (0,1):
        A=np.radians(rng.uniform(-lim,lim,(300,2)));ok=0;W=[];I=[];sizes=[]
        for a,b in A:
            walks=0; c,it,good=newton(lambda c:res(c,a,b,tight),np.array([-4*a-2*b,2*a+4*b])/(1 if tight==0 else 2))
            ok+=good
            if good: W.append(walks);I.append(it)
        print("newton lim",lim,"tight",tight,"ok",ok,"/300 walks med/max",np.median(W),max(W),"steps",np.median(I),max(I),flush=True)
    A=np.radians(rng.uniform(-120,120,(6,2)))
    for a,b in A:
        walks=0;t=time.time();c,e_,l=grid(lambda c:res(c,a,b,1.));tg=time.time()-t;wg=walks*2 # prettypath1.py in tree_of_life walks twice a try
        walks=0;t=time.time();c2,it,g=newton(lambda c:res(c,a,b,1.),np.array([-2*a-b,a+2*b]));tn=time.time()-t
        print("grid",c.round(3),"err deg %.2f"%e_,"levels",l,"walks",wg,"%.2fs"%tg,"| newton",c2.round(3),g,walks,"%.4fs"%tn)
    # cubic curvature: both curvatures given (chord length 1)
    for lim,kl in((60,4),(120,8)):
        ok=0;W=[];Ls=[]
        for a,b,k0,k1 in zip(*np.radians(rng.uniform(-lim,lim,(2,300))),*rng.uniform(-kl,kl,(2,300))):
            def f(p):
                L,q=p
                lin=(k0+(k1-k0)*s)*L; B=(b-a)-(k0+k1)/2*L
                k=lin+6*B*s*(1-s)+q*s*(1-s)*(1-2*s)*60
                z,T=walk(k); z=z*L*np.exp(1j*a)-1
                return np.array([z.real,z.imag])
            walks=0;c,it,g=newton(f,np.array([1+(a*a+b*b)/20,0.]))
            g=g and c[0]>0; ok+=g
            if g: W.append(walks);Ls.append(c[0])
        print("cubic lim",lim,"curv",kl,"ok",ok,"/300 walks",np.median(W),max(W),"length med/max",np.median(Ls),max(Ls),flush=True)
