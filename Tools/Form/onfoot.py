import json,sys,numpy as np
from scipy import ndimage
top,ways,names=sys.argv[1],sys.argv[2],sys.argv[3].split(','); g=np.memmap(top,'<f4','r',shape=(2305,2049)); W={w['id']:w for w in json.load(open(ways))['ways']}
def at(x,z):
    u,v=(np.asarray(z)+312)*4,(np.asarray(x)+256)*4; j,i=np.floor(u).astype(int).clip(0,2303),np.floor(v).astype(int).clip(0,2047); a,b=u-j,v-i
    return (g[j,i]*(1-b)+g[j,i+1]*b)*(1-a)+(g[j+1,i]*(1-b)+g[j+1,i+1]*b)*a
for n in names:
    p=np.array([q[:2] for q in W[n]['points']],float); d=np.r_[0,np.cumsum(np.hypot(*np.diff(p,axis=0).T))]; keep=np.r_[True,np.diff(d)>0]; p,d=p[keep],d[keep]; o=np.arange(0,d[-1],.25); x,z=np.interp(o,d,p[:,0]),np.interp(o,d,p[:,1]); tx,tz=np.gradient(ndimage.gaussian_filter1d(x,3)),np.gradient(ndimage.gaussian_filter1d(z,3)); l=np.hypot(tx,tz)+1e-9; tx,tz=tx/l,tz/l
    off=np.arange(-1.5,1.51,.25); Y=np.array([at(x-tz*k,z+tx*k) for k in off])
    def body(half):
        m=int(half/.25); best=None
        for c in range(m,len(off)-m):
            s=Y[c-m:c+m+1]; y=s.mean(0); cross=np.abs(s[-1]-s[0])/(2*half); bad=cross+.02*abs(off[c])
            if best is None: B,H=bad.copy(),y.copy()
            else: k=bad<B; B[k],H[k]=bad[k],y[k]
            best=1
        H=ndimage.median_filter(H,5); r=np.r_[np.abs(H[6:]-H[:-6])/1.5,np.zeros(6)]; return B,r
    out=[]
    for who,half,rise,cross in (('man',.25,1.0,.9),('horse',.5,.45,.35)):
        B,r=body(half); bad=(r>rise)|(B>cross); lab,k=ndimage.label(bad); runs=[(np.where(lab==i)[0]) for i in range(1,k+1)]; runs=[q for q in runs if len(q)>=3]; runs.sort(key=lambda q:-len(q))
        out.append('%s: %s'%(who,'free' if not runs else '%d m bad in %d places, '%(sum(map(len,runs))/4,len(runs))+'; '.join('(%.0f,%.0f) %.1f m rise %d%% cross %d%%'%(x[q].mean(),z[q].mean(),len(q)/4,100*r[q].max(),100*B[q].max()) for q in runs[:4])))
    print('%-17s %4.0f m | %s'%(n,d[-1],' | '.join(out)))
