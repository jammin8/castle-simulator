import sys,json,functools
print=functools.partial(print,flush=True)
import numpy,numpy as np
from relief15 import *
import mesh15
from PIL import Image
n=sys.argv[1]; box=dict(slope=(112,188,7,83),field=(-48,92,37,113))[n]; l,H,h,base,ruts,x=build(json.load(open("r14.json")),box); print(x["info"])
y=h+ruts(l.X.ravel(),l.Z.ravel()).reshape(l.shape); o=[]
for q in (l.h00,y):
    gz,gx=np.gradient(q,S); u=1/np.sqrt(1+gx**2+gz**2); o.append(np.c_[tuple(np.clip((-gx*s-gz*.2+.6)*u,0,1.1)/1.1*255 for s in (.7,-.7))])
Image.fromarray(np.r_[tuple(o)].astype("u1")).save(f"view/r-{n}.png"); np.savez(f"{n}.npz",h=h,y=y,h0=l.h00,k=H["k"],box=np.array(l.box))
Image.fromarray(np.c_[tuple(np.clip(q,0,1)*255 for q in (H['k'],H['tight'],H['cap']*3,x['grass'],x['thick'],x['amount'],x['heads']*4))].astype('u1')).save(f'view/r-{n}-maps.png')
t=time.time(); P,T,K,G,rest=mesh15.rework(l,H,h,base,ruts,json.load(open("r14.json"))["mesh"]); print("mesh seconds",round(time.time()-t,1),"open or doubled edges",mesh15.sound(T)); c=P[T].mean(1); m=(abs(c[:,0]-(box[0]+box[1])/2)<200)&(abs(c[:,2]-(box[2]+box[3])/2)<200); u,W=np.unique(T[m],return_inverse=True); mesh15.store(f"{n}-new.vmsh",P[u],W.reshape(-1,3),K[m],G[m])
