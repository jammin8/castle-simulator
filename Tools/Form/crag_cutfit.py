import sys; sys.path.insert(0,'Tools/Form')
import numpy as np, crag_ways as W, manifold3d as m
from scipy import ndimage as nd
H=np.fromfile('../valley/r14/now/top.f32','<f4').reshape(2305,2049); E=3-np.fromfile('../../thirteen/rock/crag-keep.u8','u1').reshape(1153,1025)/40.
def span(P,F,X,Z,want):
    T=np.full(X.shape,-99.) if want>0 else np.full(X.shape,99.); xs,zs=X[:,0],Z[0]; c=P[F]
    for t in c:
        a,b=np.searchsorted(xs,[t[:,0].min(),t[:,0].max()]); p,q=np.searchsorted(zs,[t[:,2].min(),t[:,2].max()])
        if a==b or p==q: continue
        x,z=X[a:b,p:q],Z[a:b,p:q]; d=(t[1,2]-t[2,2])*(t[0,0]-t[2,0])+(t[2,0]-t[1,0])*(t[0,2]-t[2,2])
        if abs(d)<1e-12: continue
        u=((t[1,2]-t[2,2])*(x-t[2,0])+(t[2,0]-t[1,0])*(z-t[2,2]))/d; v=((t[2,2]-t[0,2])*(x-t[2,0])+(t[0,0]-t[2,0])*(z-t[2,2]))/d; w=1-u-v; y=u*t[0,1]+v*t[1,1]+w*t[2,1]; k=(u>=0)&(v>=0)&(w>=0)
        T[a:b,p:q]=np.where(k,(np.maximum if want>0 else np.minimum)(T[a:b,p:q],y),T[a:b,p:q])
    return T
import os
OUT=sys.argv[1]; os.makedirs(OUT,exist_ok=True)
for s in sys.argv[2:]:
    P,F,K=W.read(f'../../thirteen/rock/crag-{s}-cut.vmsh'); Pr,Fr,_=W.read((os.environ.get('ROCK') or '../../thirteen/rock')+f'/crag-{s}.vmsh'); M=m.Manifold(m.Mesh64(P,F.astype('u8')))
    lo,hi=P.min(0),P.max(0); g=.25; X,Z=np.meshgrid(np.arange(lo[0],hi[0],g)+.0131,np.arange(lo[2],hi[2],g)+.0171,indexing='ij'); print(s,M.status(),len(F),'pieces',len(M.decompose()) if M.num_tri() else '-',lo.round(1),hi.round(1))
    bot=span(P,F,X,Z,-1); rock=span(Pr,Fr,X,Z,1); at=lambda A,k:A[np.clip(np.round((Z+312)*k).astype(int),0,A.shape[0]-1),np.clip(np.round((X+256)*k).astype(int),0,A.shape[1]-1)]
    land=at(H,4); e=at(E,2); bad=(bot<90)&(land-bot>.1)&(rock<bot-.6)&(e<float(os.environ.get('DEEP','3'))); L,n=nd.label(bad); wide=np.zeros_like(bad)
    for i in range(1,n+1):
        k=L==i
        if k.sum()*g*g>.4: print('  %.1f m2 deepest %.2f  x %.1f..%.1f z %.1f..%.1f  e %.1f..%.1f'%(k.sum()*g*g,(land-bot)[k].max(),X[k].min(),X[k].max(),Z[k].min(),Z[k].max(),e[k].min(),e[k].max()))
        if k.sum()*g*g>float(os.environ.get('LEAST','5')): wide|=nd.binary_dilation(k,iterations=2)&((rock<bot-.3)|(rock<-50))
    wide=nd.binary_opening(wide,iterations=1) if not os.environ.get('LEAST') else wide
    import crag_one as O
    prisms=[]
    for i in range(X.shape[0]):
        r=np.flatnonzero(np.diff(np.r_[0,wide[i].astype(int),0]))
        for a,b in zip(r[::2],r[1::2]): prisms.append(m.Manifold.cube([g+.002,120,(b-a)*g+.002]).translate([X[i,0]-g/2-.001,-40,Z[0,a]-g/2-.001]))
    if prisms: cut=(M-m.Manifold.batch_boolean(prisms,m.OpType.Add)).simplify(.002)
    else: cut=M
    parts=[p for p in cut.decompose() if p.volume()>.05]; cut=m.Manifold.batch_boolean(parts, m.OpType.Add); q=cut.to_mesh64(); v=np.asarray(q.vert_properties)[:,:3]; t=np.asarray(q.tri_verts).astype('<i4')
    open(f'{OUT}/crag-{s}-cut.vmsh','wb').write(b'VMSH'+np.array([len(v),len(t)],'<u4').tobytes()+v.astype('<f8').tobytes()+t.tobytes()+np.zeros(len(t),'u1').tobytes()+np.zeros(len(t),'<i4').tobytes())
    side=np.fromfile(f'../../thirteen/rock/crag-{s}-keep.u8','u1').reshape(1153,1025); jj=np.round((X[wide]+256)*2).astype(int); ii=np.round((Z[wide]+312)*2).astype(int); new=side.copy(); new[ii,jj]=np.maximum(new[ii,jj],140); new.tofile(f'{OUT}/crag-{s}-keep.u8'); print(s,'cut',len(F),'to',len(t),'volume',round(M.volume(),1),'to',round(cut.volume(),1),'kinds in',np.unique(K),'keep changed',int((new!=side).sum()))
