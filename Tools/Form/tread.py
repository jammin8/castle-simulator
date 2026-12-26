import sys,json,heapq,numpy as np
from scipy import ndimage
f,x0,z0,s,nx,nz=sys.argv[1],*map(float,sys.argv[2:5]),int(sys.argv[5]),int(sys.argv[6]); A=np.array(eval(sys.argv[7]),float); wide=float(sys.argv[8]); q=np.fromfile(f,'<f4').reshape(nz,nx,2); y,t=q[...,0].astype(float),q[...,1]
r=max(1,int(round(wide/2/s))); disk=np.hypot(*np.mgrid[-r:r+1,-r:r+1])<=r+.01
thin=ndimage.minimum_filter(t,footprint=disk); lo=ndimage.minimum_filter(y,footprint=disk); hi=ndimage.maximum_filter(y,footprint=disk); m=ndimage.uniform_filter(y,2*r+1)
print('thin rock under 1 m: %.0f m2 of the piece'%((t<1).sum()*s*s))
ok=thin>=1.5
def path(a,b):
    st=(int(round((a[1]-z0)/s)),int(round((a[0]-x0)/s))); en=(int(round((b[1]-z0)/s)),int(round((b[0]-x0)/s))); D={st:0}; V={}; h=[(0,st)]
    while h:
        d,p=heapq.heappop(h)
        if p==en: break
        if d>D[p]: continue
        for dj in (-2,-1,0,1,2):
            for di in (-2,-1,0,1,2):
                if (dj,di)==(0,0) or (abs(dj)==2 and abs(di)!=1) or (abs(di)==2 and abs(dj)!=1): continue
                n=(p[0]+dj,p[1]+di)
                if not(0<=n[0]<nz and 0<=n[1]<nx) or not ok[n]: continue
                l=np.hypot(dj,di)*s; g=abs(m[n]-m[p])/l
                if g>.9: continue
                c=d+l*(1+3*max(0,g-.2)+1.6*max(0,(hi[n]-lo[n])/wide-.35))
                if c<D.get(n,1e9): D[n]=c; V[n]=p; heapq.heappush(h,(c,n))
    if en not in V: return None
    o=[en]
    while o[-1] in V: o.append(V[o[-1]])
    return o[::-1]
allp=[]
for a,b in zip(A,A[1:]):
    p=path(a,b)
    if p is None: print('no way from',a,'to',b); continue
    allp+=p
P=np.array([(x0+i*s,m[j,i],z0+j*s) for j,i in allp]); d=np.r_[0,np.cumsum(np.hypot(np.diff(P[:,0]),np.diff(P[:,2])))]; o=np.arange(0,d[-1],2.0); L=np.c_[np.interp(o,d,P[:,0]),np.interp(o,d,P[:,1]),np.interp(o,d,P[:,2])]
g=np.abs(np.diff(L[:,1]))/2; side=[(hi[j,i]-lo[j,i]) for j,i in allp]; th=[thin[j,i] for j,i in allp]
print('length %.0f m, steepest over 2 m %d%%, most fall across %.1f m wide tread %.2f m, thinnest rock %.1f m'%(d[-1],100*g.max(),wide,max(side),min(th))); print([[round(float(v),1) for v in p] for p in L])
