import sys,time; sys.path[:0]=['Tools/Form/next','Tools/Form']
import wild_try as T, world as w, numpy as np
t=time.time(); box=list(map(float,sys.argv[2].split(","))); P=T.load(); g=w.Ground(T.OUT+"/ground"); W=w.World(g); W.part="places"; T.made(W,list(P.JOBS)); P.after(W)
b,o,tags,gid=w.join(W,w.patch(g,*box,float(sys.argv[3]))); print(b.status().name,b.num_tri(),round(time.time()-t,1),"s")
q=w.arrays(b,o,gid); w.save(T.OUT+"/"+sys.argv[1],*q,tags,W); print(round(time.time()-t,1),"s")
