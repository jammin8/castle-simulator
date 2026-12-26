import sys,numpy as np
r=sys.argv[1]; f=open(r+".vmsh","rb"); f.read(4); n,m=np.fromfile(f,"u4",2); p=np.fromfile(f,"f8",3*n).reshape(-1,3); t=np.fromfile(f,"i4",3*m).reshape(-1,3); np.fromfile(f,"u1",m); g=np.fromfile(f,"i4",m)
own={}
for l in open(r+".names"):
    q=l.split()
    if q and q[0]=="tag": own[int(q[1])]=q[-1]
a,b,c=p[t[:,0]],p[t[:,1]],p[t[:,2]]; e=np.stack([np.linalg.norm(b-a,axis=1),np.linalg.norm(c-b,axis=1),np.linalg.norm(a-c,axis=1)]); s=np.linalg.norm(np.cross(b-a,c-a),axis=1); lo=np.sort(e,0); ang=np.degrees(np.arcsin(np.clip(s/np.maximum(lo[1]*lo[2],1e-12),0,1)))
o=np.array([own.get(i,"land") for i in range(-1,g.max()+1)])[g+1]
for k in np.unique(o): q=o==k; print(f"{k:12s} {q.sum():8d} triangles, under 15 degrees {100*(ang[q]<15).mean():5.1f} %")
