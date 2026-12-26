import numpy as np,sys
from scipy.spatial import cKDTree
from scipy import ndimage as nd
S=(1153,1025); r=lambda f,s=S:np.fromfile(f,'<f4').reshape(s).astype(float)
def run(name,p,t,box=None):
    d=p-t; m=d>4
    if box: q=np.zeros(S,bool); q[box]=True; m&=q
    i,j=np.where(m); near=nd.binary_dilation(m,iterations=24); a,b=np.where(near[:-1,:-1]); pts=[]
    for u in(0,.25,.5,.75):
        for v in(0,.25,.5,.75): pts.append(np.c_[(b+u)*.5,p[a,b]*(1-u)*(1-v)+p[a,b+1]*u*(1-v)+p[a+1,b]*(1-u)*v+p[a+1,b+1]*u*v,(a+v)*.5])
    dist,_=cKDTree(np.vstack(pts)).query(np.c_[j*.5,t[i,j],i*.5]); o=np.zeros(S); o[i,j]=dist
    print(name,'under by >4 m: %.0f m2, deepest %.1f | truly further than 3 m from the planned surface: %.0f, 4 m: %.0f, 5 m: %.0f, 6 m: %.0f, furthest %.1f'%(m.sum()/4,d[m].max(),*[(dist>k).sum()/4 for k in(3,4,5,6)],dist.max()))
    l,n=nd.label(nd.binary_dilation(o>5,iterations=3)); 
    for k in np.argsort(-nd.sum(o>5,l,range(1,n+1)))[:6]:
        w=(l==k+1)&(o>5); c=np.unravel_index(np.where(w,o,0).argmax(),S); print('    %.0f m2 over 5 m, furthest %.1f at (%.1f,%.1f)'%(w.sum()/4,o[c],c[1]/2-256,c[0]/2-312))
if __name__=='__main__':
    t=np.fromfile(sys.argv[2],'<f4'); run('built rock against planned ground',r(sys.argv[1]),(t.reshape(2305,2049)[::2,::2] if t.size>1153*1025 else t.reshape(S)).astype(float))
