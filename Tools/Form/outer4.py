import sys,json,struct,time,hashlib,numpy as np; sys.path.insert(0,"tool"); sys.path.insert(0,"try")
from outer2 import ground
from scipy.sparse import coo_matrix,vstack,identity; from scipy.sparse.linalg import lsqr
T0=time.time(); say=lambda *a: print("%4.0f s"%(time.time()-T0),*a,flush=True)
S="rounds/round-14b/world.form"; D="rounds/round-14c/world.form"; b=open(S,"rb").read(); n=struct.unpack("<I",b[8:12])[0]; j=json.loads(b[12:12+n]); base=(12+n+15)//16*16
def grid(g): return np.frombuffer(b,"<f4",g["columns"]*g["rows"],base+g["heights"]).reshape(g["rows"],g["columns"]).astype(float)
def at(H,g,x,z):
    u=np.clip((x-g["x0"])/g["step"],0,g["columns"]-1); v=np.clip((z-g["z0"])/g["step"],0,g["rows"]-1); i=np.minimum(u.astype(int),g["columns"]-2); k=np.minimum(v.astype(int),g["rows"]-2); u=u-i; v=v-k
    return (H[k,i]*(1-u)+H[k,i+1]*u)*(1-v)+(H[k+1,i]*(1-u)+H[k+1,i+1]*u)*v
o,q=j["outer"],j["ground"]; O,I=grid(o),grid(q); C=2049; s=4.; ax=-4096+s*np.arange(C); X,Z=np.meshgrid(ax,ax)
def drawn(x,z): return np.concatenate([ground(x[a:a+500000],z[a:a+500000])[0] for a in range(0,len(x),500000)])
P=drawn(X.ravel(),Z.ravel()).reshape(C,C); miss=~np.isfinite(P); old=at(O,o,X,Z); say("points; no drawn ground at %d of %d, inside 1024 m %d"%(miss.sum(),C*C,(miss&(abs(X)<=1024)&(abs(Z)<=1024)).sum())); P[miss]=old[miss]
L=1024; a0=(4096-L)//4; c=2*L//4+1; p=(np.arange(-L+.5,L,1.)); x,z=(v.ravel() for v in np.meshgrid(p,p)); X1=q["x0"]+q["step"]*(q["columns"]-1); Z1=q["z0"]+q["step"]*(q["rows"]-1)
k=~((x>q["x0"]+4)&(x<X1-4)&(z>q["z0"]+4)&(z<Z1-4)); x,z=x[k],z[k]; y=drawn(x,z); ok=np.isfinite(y); say("samples",len(x),"without ground",(~ok).sum()); x,z,y=x[ok],z[ok],y[ok]; w=np.ones(len(x))
bx=np.arange(q["x0"],X1+.1,.5); bz=np.arange(q["z0"],Z1+.1,.5); ex=np.concatenate([bx,bx,np.full(len(bz),q["x0"]),np.full(len(bz),X1)]); ez=np.concatenate([np.full(len(bx),q["z0"]),np.full(len(bx),Z1),bz,bz]); ey=at(I,q,ex,ez)
def rows(x,z,w):
    u=(x+L)/s; v=(z+L)/s; i=np.minimum(u.astype(int),c-2); m=np.minimum(v.astype(int),c-2); u=u-i; v=v-m; r=np.arange(len(x))
    return coo_matrix((np.concatenate([(1-u)*(1-v)*w,u*(1-v)*w,(1-u)*v*w,u*v*w]),(np.tile(r,4),np.concatenate([m*c+i,m*c+i+1,(m+1)*c+i,(m+1)*c+i+1]))),shape=(len(x),c*c)).tocsr()
start=P[a0:a0+c,a0:a0+c].copy(); f=start.ravel(); reg=np.full((c,c),.05); reg[[0,-1]]=100; reg[:,[0,-1]]=100; reg=reg.ravel()
from scipy.sparse import diags
A=vstack([rows(x,z,w),rows(ex,ez,np.full(len(ex),6.)),diags(reg)]).tocsr(); r=np.concatenate([y,ey*6,f*reg])-A@f; g=lsqr(A,r,iter_lim=200,atol=1e-7,btol=1e-7); say("fit stop",g[1],"rounds",g[2]); H=P.copy(); H[a0:a0+c,a0:a0+c]=(f+g[0]).reshape(c,c); H=H.astype("<f4")
G=np.pad(H.astype(float),1,"edge"); dx=G[1:-1,2:]-G[1:-1,:-2]; dz=G[2:,1:-1]-G[:-2,1:-1]; K=np.full((C,C),8,"u1"); t=np.hypot(dx,dz)/(2*s); K[1:-1,1:-1]=np.where(t>1,0,np.where(t>.62,4,np.where(H>210,16,8)))[1:-1,1:-1]
N=np.stack([-dx,np.full((C,C),2*s),-dz],-1); N/=np.linalg.norm(N,axis=-1)[...,None]; N=np.rint(N*127).astype("i1")
ON=np.frombuffer(b,"i1",3*o["columns"]*o["rows"],base+o["normals"]).reshape(-1,3); print("old normals length",np.percentile(np.linalg.norm(ON.astype(float),axis=1),[0,50,100]),"new",np.percentile(np.linalg.norm(N.reshape(-1,3).astype(float),axis=1),[0,50,100]))
OK=np.frombuffer(b,"u1",o["columns"]*o["rows"],base+o["kinds"]).reshape(o["rows"],o["columns"]); print("kinds, share old/new:",{int(v):(round(float((OK==v).mean()),4),round(float((K==v).mean()),4)) for v in np.union1d(OK,K)})
data=bytearray(b[base:]); new=dict(o,step=4,columns=C,rows=C)
for name,v in (("heights",H),("kinds",K),("normals",N)): data+=b"\0"*(-len(data)%4); new[name]=len(data); data+=v.tobytes()
text=b[12:12+n].rstrip(b" "); head=b"\"outer\":"; i=text.index(head)+len(head); e=text.index(b"}",i)+1; assert json.loads(text[i:e])==o; text=text[:i]+json.dumps(new,separators=(",",":")).encode()+text[e:]
text+=b" "*(-(12+len(text))%16384); out=b"VFORM003"+struct.pack("<I",len(text))+text; out+=b"\0"*(-len(out)%16); assert len(out)%16==base%16; out+=bytes(data); open(D,"wb").write(out)
c2=json.loads(text); m={k for k in j if j[k]!=c2[k]}; print("index parts changed:",m,"; old data unchanged:",out[len(out)-len(data):][:len(b)-base]==b[base:]); print("size %.1f -> %.1f MB"%(len(b)/1e6,len(out)/1e6),hashlib.md5(out).hexdigest())
def report(name,gi,F):
    v=at(F,gi,ex,ez)-ey; print("seam",name,"median %.2f 90%% %.2f most %.2f m"%(*np.percentile(abs(v),[50,90]),abs(v).max()),"south edge most %.2f"%abs(v[len(bx):2*len(bx)]).max())
report("before",o,O); report("after",new,H.astype(float)); r=np.random.default_rng(1)
for name,x0,x1,z0,z1 in (("camp and front valley",-120,120,266,480),("further front",-150,150,480,700),("west",-400,-258,-200,200),("east",258,400,-200,200),("all to 1000 m",-1000,1000,-1000,1000),("beyond",-3000,3000,1100,3000)):
    x=r.uniform(x0,x1,20000); z=r.uniform(z0,z1,20000); k=~((x>q["x0"])&(x<X1)&(z>q["z0"])&(z<Z1)); x,z=x[k],z[k]; y=ground(x,z)[0]
    for t,gi,F in (("before",o,O),("after",new,H.astype(float))):
        e=abs(at(F,gi,x,z)-y); e=e[np.isfinite(e)]; print("%-22s %-6s median %.2f 90%% %.2f 99%% %.2f most %.1f m; over 0.3 m %.1f %%"%(name,t,*np.percentile(e,[50,90,99]),e.max(),100*(e>.3).mean()),flush=True)
say("done")
