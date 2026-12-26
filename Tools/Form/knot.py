import sys,numpy as np
exec(open("slim.py").read().split("for a in sys.argv")[0])
p,t=mesh(sys.argv[1]); q=p[t]; g=q.mean(1); k=(g[:,0]>-80)&(g[:,0]<-58)&(g[:,2]>-60)&(g[:,2]<-38); q=q[k]; g=g[k]; t=t[k]
n=np.cross(q[:,1]-q[:,0],q[:,2]-q[:,0]); A=np.linalg.norm(n,axis=1)+1e-12; e=np.stack([np.linalg.norm(q[:,(i+2)%3]-q[:,(i+1)%3],axis=1) for i in range(3)]); s=A/(e.max(0)**2)<0.25
H,x,z=np.histogram2d(g[s,0],g[s,2],bins=[np.arange(-80,-57,1.),np.arange(-60,-37,1.)]); print(sys.argv[1],len(q),"thin",s.sum(),"median longest edge of thin %.3f"%np.median(e[:,s].max(0)))
for v in np.argsort(-H.ravel())[:8]:
    a,b=np.unravel_index(v,H.shape); m=s&(np.floor(g[:,0])==x[a])&(np.floor(g[:,2])==z[b])
    if m.sum(): print("  %d at (%.1f,%.1f) y %.1f..%.1f"%(H[a,b],x[a]+.5,z[b]+.5,g[m,1].min(),g[m,1].max()))
