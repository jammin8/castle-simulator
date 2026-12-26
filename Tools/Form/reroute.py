import sys,json,struct,numpy as np
sys.path.insert(0,"tool"); from cast import World
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra
R="rounds15/t4"; b=open(R+"/raw.floors","rb").read(); x0,z0,st=struct.unpack("<3f",b[8:20]); nx,nz,n,co=struct.unpack("<4I",b[20:36]); a=256
start=np.frombuffer(b,"<u4",nx*nz+1,a).astype(np.int64); a+=(start.size*4+63)//64*64; y=np.frombuffer(b,"<f4",n,a); cell=np.repeat(np.arange(nx*nz),np.diff(start)); X=x0+(cell%nx+.5)*st; Z=z0+(cell//nx+.5)*st
w=World(R+"/world.vmsh","../out/hit"); W={v["id"]:v for v in json.load(open("ways.json"))["ways"]}
J=[("over-west",20,25,14),("over-west",50,55,12)]
J+= [tuple([q[0]]+[None,None,float(q[3])]+[(float(q[1]),float(q[2]))]) for q in (l.split() for l in ("over-east 146.4 -200.2 14","over-east 157.5 -200.9 14","ditch-floor 34.7 -112 14","ditch-floor 45.7 -112 14","cabin-wood -101.9 -27.2 14","till-bank -53.8 58.5 14"))]
allk=[];jobs=[]
for j in J:
    P=np.array([p[:3] for p in W[j[0]]["points"]],float)
    if j[1] is None:
        c=np.array(j[4]); d=np.hypot(*(P[:,:2]-c).T); s=[]
        for i in range(len(P)-1):
            u=P[i+1,:2]-P[i,:2]; t=np.clip(((c-P[i,:2])@u)/(u@u),0,1); s.append(np.hypot(*(P[i,:2]+u*t-c)))
        i=int(np.argmin(s)); lo,hi=i,i+1
        while lo>0 and np.hypot(*(P[lo,:2]-c))<4: lo-=1
        while hi<len(P)-1 and np.hypot(*(P[hi,:2]-c))<4: hi+=1
    else: lo,hi=j[1],j[2]
    A,B=P[lo],P[hi]; q=np.concatenate([np.linspace(P[i],P[i+1],40) for i in range(lo,hi)])
    box=(X>q[:,0].min()-j[3])&(X<q[:,0].max()+j[3])&(Z>q[:,1].min()-j[3])&(Z<q[:,1].max()+j[3])&(y>q[:,2].min()-9)&(y<q[:,2].max()+9)
    k=np.flatnonzero(box); jobs.append((j[0],lo,hi,P,A,B,k)); allk.append(k)
o=np.concatenate(allk); r=np.stack([X[o],y[o]+.5,Z[o]],1); d,_,f=w.cast(r,np.tile([0,-1.,0],(len(o),1))); cut=np.array(["way cut" in w.name(q) for q in f]); at0=0
out={}
for name,lo,hi,P,A,B,k in jobs:
    c_=cut[at0:at0+len(k)]; at0+=len(k); at=np.full(n,-1); g=~c_; at[k[g]]=np.flatnonzero(g); E=[]
    for dx in (-1,0,1):
        for dz in (-1,0,1):
            if not dx and not dz: continue
            c=cell[k]+dx+dz*nx; L=st*np.hypot(dx,dz); most=min(.42,1.3*L+.02)
            for lift in range(6):
                t=start[np.clip(c,0,nx*nz-1)]+lift; ok=(t<start[np.clip(c,0,nx*nz-1)+1])&g; u=np.flatnonzero(ok); v=at[t[ok]]; h=v>=0; u,v=u[h],v[h]; dy=abs(y[k[u]]-y[k[v]]); h=dy<=most*.9
                E.append((u[h],v[h],L*(1+5*(dy[h]/L)**2)))
    u,v,c=(np.concatenate(e) for e in zip(*E)); G=coo_matrix((c,(u,v)),shape=(len(k),)*2).tocsr()
    def near(p): return np.flatnonzero((np.hypot(X[k]-p[0],Z[k]-p[1])<1.6)&(abs(y[k]-p[2])<2.5)&g)
    s,e=near(A),near(B); D,pre,_=dijkstra(G,indices=s,return_predecessors=True,min_only=True) if len(s) else (np.array([]),None,None)
    print("==",name,lo,hi,A.tolist(),B.tolist(),"cells",len(s),len(e),"cuts",int(c_.sum()))
    if not len(s) or not len(e) or not np.isfinite(D[e].min()): print("   NO ROUTE"); continue
    i=e[np.argmin(D[e])]; path=[]
    while i>=0: path.append(i); i=pre[i]
    path=np.array(path[::-1]); Q=np.c_[X[k[path]],Z[k[path]],y[k[path]]]; s=np.r_[0,np.cumsum(np.hypot(*np.diff(Q[:,:2],axis=0).T))]; keep=[0]
    from math import hypot
    def rdp(i,j):
        if j<=i+1: return []
        u=Q[j]-Q[i]; t=np.clip(((Q[i:j+1]-Q[i])@u)/(u@u+1e-9),0,1); dd=np.linalg.norm(Q[i:j+1]-Q[i]-t[:,None]*u,axis=1); m=int(dd.argmax())
        return rdp(i,i+m)+[i+m]+rdp(i+m,j) if dd[m]>.35 else []
    keep=[0]+rdp(0,len(Q)-1)+[len(Q)-1]; slope=np.abs(np.diff(Q[:,2]))/np.hypot(*np.diff(Q[:,:2],axis=0).T)
    print(f"   length {s[-1]:.1f} m, old {np.hypot(*np.diff(P[lo:hi+1,:2],axis=0).T).sum():.1f} m, steepest cell {slope.max():.2f}, median {np.median(slope):.2f}"); print("  ",Q[keep].round(2).tolist()); out[f"{name}/{lo}/{hi}"]=Q[keep].round(2).tolist()
json.dump(out,open("/tmp/rr.json","w"))
