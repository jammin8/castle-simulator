import json,sys,os,time
import numpy as np
from scipy import ndimage
F=sys.argv[1]; part=sys.argv[2]; T0=time.time()
P=json.load(open(F+'/plan.json')); low=np.fromfile(F+'/inner.f32','<f4').reshape(1153,1025).astype(np.float32); top=np.fromfile(sys.argv[4]+'/meshtop.f32','<f4').reshape(2305,2049); low=np.minimum(low,top[::2,::2])
def look(g,s,x,z):
    u=np.clip((np.asarray(x)+256)/s,0,g.shape[1]-1.01); v=np.clip((np.asarray(z)+312)/s,0,g.shape[0]-1.01); i=u.astype(int); j=v.astype(int); a=u-i; b=v-j
    return (g[j,i]*(1-a)+g[j,i+1]*a)*(1-b)+(g[j+1,i]*(1-a)+g[j+1,i+1]*a)*b
G=lambda x,z:look(low,.5,x,z); H=lambda x,z:look(top,.25,x,z)
C=np.array([0,-50.])
def line(k,step=1.0,keep=1.5):
    q=P['walls'][k]; L=np.array(q['line'],float); out=[]
    for n in range(len(L)-1):
        a,b=L[n],L[n+1]; d=np.hypot(*(b-a)); t=(b-a)/d; nrm=np.array([t[1],-t[0]]); nrm=nrm if nrm@((a+b)/2-C)>0 else -nrm
        for s in np.arange(step/2,d,step): out.append((k,n,*(a+t*s),*nrm,q['walk'][n],q['thick']))
    return out
R=[r for k in '012345' for r in line(k)]; X=np.array([r[2:4] for r in R]); N=np.array([r[4:6] for r in R]); Y=np.array([r[6] for r in R]); W=np.array([r[7] for r in R])
eyes=[]
for r in [r for k in P['walls'] if k in '0123456789' or k=='10' for r in line(k,3.0)]: eyes.append((r[2]+r[4]*(r[7]/2+.35),r[6]+1.45,r[3]+r[5]*(r[7]/2+.35)))
nw=len(eyes); towers=list(P['towers'].values()); g=P['great_tower']
for t in towers:
    for a in np.arange(0,2*np.pi,np.pi/6): eyes.append((t['at'][0]+np.cos(a)*(t['radius']+.35),t['top']+1.45,t['at'][1]+np.sin(a)*(t['radius']+.35)))
half=g.get('half') or g.get('size') or 7
half=half if np.isscalar(half) else max(half)/2
for a in np.arange(0,2*np.pi,np.pi/6): eyes.append((g['at'][0]+np.cos(a)*(half*1.3),g['top']+1.45,g['at'][1]+np.sin(a)*(half*1.3)))
E=np.array(eyes)
def clear(e,p,skip=.8,end=.6,step=.4):
    d=np.hypot(p[:,0]-e[0],p[:,2]-e[2]); n=int(np.ceil(d.max()/step))+1; t=np.linspace(0,1,n)[None,:]; s=t*d[:,None]; ok=(s>skip)&(s<d[:,None]-end)
    y=e[1]+(p[:,1]-e[1])[:,None]*t; h=H(e[0]+(p[:,0]-e[0])[:,None]*t,e[2]+(p[:,2]-e[2])[:,None]*t)
    return ~((h>y+.03)&ok).any(1)
def seen(p,far,E=E):
    c=np.zeros(len(p),int)
    for e in E:
        k=np.where(np.hypot(p[:,0]-e[0],p[:,2]-e[2])<far)[0]
        if len(k): c[k]+=clear(e,p[k])
    return c
def runs(m):
    out=[];a=None
    for i,v in enumerate(list(m)+[False]):
        if v and a is None: a=i
        if not v and a is not None: out.append((a,i-1)); a=None
    return out
side=lambda x,z:'south' if z>-8 else 'north' if z<-94 else 'west' if x<0 else 'east'
dr=np.gradient(ndimage.gaussian_filter(low,1.0),.5); steep=np.hypot(*dr)
walk=(steep<.9); lab,_=ndimage.label(walk); base=lab[int((60+312)*2),int((4+256)*2)]; good=lab==base
def foot(k):
    out=[]
    for i,(x,n,y,w) in enumerate(zip(X,N,Y,W)):
        crest=y+1.6; reach=2.8
        for _ in range(12): reach+=(min(4.4,max(.9,(crest-G(*(x+n*(w/2+reach))))*.345))-reach)*.6
        q=x+n*(w/2+reach); rise=crest-max(G(*q),G(*(x+n*(w/2+reach+2)))); s=[x+n*(w/2+d) for d in np.arange(.5,8,.5)]; gs=np.array([G(*p) for p in s]); hs=np.array([H(*p) for p in s])
        r0=int((q[1]+312)*2),int((q[0]+256)*2); st=[steep[int((p[1]+312)*2),int((p[0]+256)*2)] for p in s]
        block=(hs-gs)[1:int(reach/.5)+3].max(); stand=np.mean(np.array(st)[max(0,int(reach/.5)-1):int(reach/.5)+6]<.7)
        near=good[max(0,r0[0]-4):r0[0]+5,max(0,r0[1]-4):r0[1]+5].any()
        out.append((rise,reach,block,stand,near,G(*(x+n*(w/2+.7)))))
    return out
if part=='foot':
    D=foot(0); p=np.array([[*(x+n*(w/2+1.2)),0] for x,n,w in zip(X,N,W)]); p=np.c_[p[:,0],G(p[:,0],p[:,1])+1.1,p[:,1]]; c=seen(p,70)
    np.save('/tmp/foot-seen.npy',c); ok=np.array([d[0]<=12 and d[2]<1.0 and d[3]>=.6 and d[4] for d in D]); light=np.array([d[0]<=9.5 for d in D])
    print('%d m of outer foot; seen by none %d m, by one %d m; ladder can stand on %d m'%(len(X),(c==0).sum(),(c==1).sum(),ok.sum()))
    for k in '012345':
        m=np.array([r[0]==k for r in R]); I=np.where(m)[0]; print('wall',k,side(*X[I].mean(0)),len(I),'m; rise %.1f to %.1f, median %.1f; unseen %d, by one %d; ladder %d m; too tall %d, blocked %d, no standing %d, not reached %d'%(min(D[i][0] for i in I),max(D[i][0] for i in I),np.median([D[i][0] for i in I]),(c[I]==0).sum(),(c[I]==1).sum(),ok[I].sum(),sum(D[i][0]>12 for i in I),sum(D[i][2]>=1 for i in I),sum(D[i][3]<.6 for i in I),sum(not D[i][4] for i in I)))
        for a,b in runs(ok[I]):
            if b-a+1>=5: u,v=I[a],I[b]; print('   ladders %2d m from (%.0f, %.0f) to (%.0f, %.0f), rise %.1f to %.1f, seen from %d places'%(b-a+1,*X[u],*X[v],min(D[i][0] for i in I[a:b+1]),max(D[i][0] for i in I[a:b+1]),np.median(c[I[a:b+1]])))
        for a,b in runs(c[I]<2):
            if b-a+1>=2: u,v=I[a],I[b]; print('   blind %2d m from (%.0f, %.0f) to (%.0f, %.0f), least %d, rise %.1f, reached %s'%(b-a+1,*X[u],*X[v],c[I[a:b+1]].min(),np.median([D[i][0] for i in I[a:b+1]]),any(D[i][4] for i in I[a:b+1])))
if part=='dead':
    poly=np.array(P['ring'],float); gx,gz=np.meshgrid(np.arange(-150,152,2.),np.arange(-190,130,2.)); q=np.c_[gx.ravel(),gz.ravel()]
    a=poly; b=np.roll(poly,-1,0); ins=np.zeros(len(q),bool); dist=np.full(len(q),1e9)
    for u,v in zip(a,b):
        cond=((u[1]>q[:,1])!=(v[1]>q[:,1])); xs=(v[0]-u[0])*(q[:,1]-u[1])/((v[1]-u[1]) or 1e-9)+u[0]; ins^=cond&(q[:,0]<xs); w=v-u; t=np.clip(((q-u)@w)/(w@w),0,1); dist=np.minimum(dist,np.hypot(*(q-u-t[:,None]*w).T))
    use=(~ins)&(dist>3)&(dist<90); q=q[use]; dist=dist[use]; p=np.c_[q[:,0],G(q[:,0],q[:,1])+1.6,q[:,1]]; e=np.r_[E[:nw:3],E[nw::3]]; c=seen(p,160,e); st=steep[((q[:,1]+312)*2).astype(int),((q[:,0]+256)*2).astype(int)]
    M=np.zeros(gx.shape,int); idx=np.where(use)[0]; hid=(c==0)&(st<.9); f=np.zeros(gx.size,bool); f[idx]=hid; L,n=ndimage.label(f.reshape(gx.shape)); D=np.full(gx.size,99.); D[idx]=dist
    S=lambda x,z:'south' if z>abs(x)*.9-45 and z>0 else 'north' if z<-95 and abs(x)<abs(z+95)*1.5+45 else 'west' if x<0 else 'east'
    sd=np.array([S(*v) for v in q]); print('eyes',len(e),'cells',len(q),'%.0f s'%(time.time()-T0))
    for s in ('south','west','north','east'):
        m=(sd==s)&(st<.9); print(s,'ground a man can stand on within 90 m %d m2, hidden %d%%; within 30 m of the wall hidden %d%%'%(m.sum()*4,100*np.mean(c[m]==0),100*np.mean(c[m&(dist<30)]==0)))
    rows=[]
    for i in range(1,n+1):
        z,x=np.where(L==i); 
        if len(z)>=8: rows.append((len(z)*4,gx[0,x].mean(),gz[z,0].mean(),D.reshape(gx.shape)[z,x].min(),gx[0,x].min(),gx[0,x].max(),gz[z,0].min(),gz[z,0].max()))
    for r in sorted(rows,reverse=True)[:34]: print('  hidden %5d m2 round (%.0f, %.0f), %3.0f m from the wall at the nearest, x %.0f to %.0f, z %.0f to %.0f, %s'%(*r,S(r[1],r[2])))
if part=='views':
    J=json.load(open(sys.argv[3])); e=np.r_[E[:nw:3],E[nw::3]]
    for q in J['hides']:
        r=min(8,(q.get('area',80)/3.14)**.5); pts=[(q['x']+a*r*np.cos(t),q['z']+a*r*np.sin(t)) for a in (0,.5,1) for t in np.arange(0,6.2,.8)]; p=np.array([[x,G(x,z)+1.6,z] for x,z in pts]); c=seen(p,190,e); l=p.copy(); l[:,1]-=.7; d=seen(l,190,e)
        print('hide %-14s (%4.0f, %4.0f) standing hidden %3d%%, crouched %3d%%'%(q['id'],q['x'],q['z'],100*np.mean(c==0),100*np.mean(d==0)))
    o=(176.8,75.7); y=max(H(*o),G(*o))+1.6; print('hearth ground %.1f top %.1f'%(G(*o),H(*o)))
    for name,x,z,h in [('Great tower top',g['at'][0],g['at'][1],None),('south bridge',0,121,1.6),('Old Dam',-12,176,1.6),('field',0,60,1.6),('field west',-30,75,1.6),('field east',35,60,1.6),('camp',0,215,1.6),('Crown gate',0,8,1.6)]:
        ty=g['top']+1.6 if h is None else G(x,z)+h; n=600; t=np.linspace(0,1,n); m=(H(o[0]+(x-o[0])*t,o[1]+(z-o[1])*t)-(y+(ty-y)*t)); d=np.hypot(x-o[0],z-o[1]); k=(t*d>1.5)&((1-t)*d>(9 if h is None else 1.5)); i=np.where(k)[0][m[k].argmax()]; print('  hearth to %-15s %s, least room %.1f m at (%.0f, %.0f)'%(name,'open' if m[k].max()<0 else 'SHUT',-m[k].max(),o[0]+(x-o[0])*t[i],o[1]+(z-o[1])*t[i]))
print('%.0f s'%(time.time()-T0))
