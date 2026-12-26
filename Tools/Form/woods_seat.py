import json,re,sys,argparse,numpy as np
from pathlib import Path
from collections import Counter
ap=argparse.ArgumentParser()
for a in ('world','round','front','woods','out'): ap.add_argument('--'+a,type=Path,required=True)
ap.add_argument('--check',action='store_true');arg=ap.parse_args()
KN='spruce pine larch birch rowan alder beech oak ash apple willow hazel thorn gorse juniper dwarf bramble heath reed snag stump fallen bracken sedge grass'.split()
M=np.memmap(arg.world,'u1','r');size=int(np.frombuffer(M[8:12],'<u4')[0]);form=json.loads(bytes(M[12:12+size]));base=(12+size+15)//16*16;names,pieces=form['kinds'],form['pieces'];code={n:i for i,n in enumerate(names)}
raw=arg.woods.read_bytes();count,stride=(int(v) for v in np.frombuffer(raw[8:16],'<u4'));old=np.dtype([('x','<f4'),('z','<f4'),('h','<u2'),('s','<u2'),('k','u1'),('r','u1'),('q','<u2')]);new=np.dtype(old.descr+[('y','<f4'),('e','<i2'),('n','<i2')])
A=np.frombuffer(raw[16:16+count*stride],{16:old,24:new}[stride]);x,z,h,k=A['x'].astype(float),A['z'].astype(float),A['h']/100,A['k'].astype(int);n=len(A)
front=json.load(open(arg.front));wood=np.isin(k,[0,1,2,3,4,5,6,7,8,9,19])|((k==10)&(h>4.6));moved=np.zeros(n,bool)
for turn in range(0 if stride==24 else 3):
    for w in front['ways']:
        q=np.array([s[:2] for s in w['stations']],float);best=np.full(n,99.);cx,cz=x.copy(),z.copy()
        for a,c in zip(q[:-1],q[1:]):
            i=np.nonzero((x>min(a[0],c[0])-2)&(x<max(a[0],c[0])+2)&(z>min(a[1],c[1])-2)&(z<max(a[1],c[1])+2))[0]
            if not len(i): continue
            v=c-a;t=np.clip(((x[i]-a[0])*v[0]+(z[i]-a[1])*v[1])/((v*v).sum() or 1),0,1);e=np.hypot(x[i]-a[0]-t*v[0],z[i]-a[1]-t*v[1]);m=e<best[i];best[i[m]]=e[m];cx[i[m]],cz[i[m]]=(a[0]+t*v[0])[m],(a[1]+t*v[1])[m]
        need=np.where(wood,.96,.66);m=(best<need)&(best>.01);r=need[m]/best[m];x[m],z[m]=cx[m]+(x[m]-cx[m])*r,cz[m]+(z[m]-cz[m])*r;moved|=m
print('moved off a way',int(moved.sum()))
g0,g1=form['ground'],form['outer']
def grid(px,pz):
    out=np.zeros(len(px));inn=(px>=g0['x0'])&(px<=g0['x0']+(g0['columns']-1)*g0['step'])&(pz>=g0['z0'])&(pz<=g0['z0']+(g0['rows']-1)*g0['step'])
    for g,m in ((g0,inn),(g1,~inn)):
        a=base+g['heights'];H=np.frombuffer(M[a:a+g['columns']*g['rows']*4],'<f4').reshape(g['rows'],g['columns']);u,v=np.clip((px[m]-g['x0'])/g['step'],0,g['columns']-1.001),np.clip((pz[m]-g['z0'])/g['step'],0,g['rows']-1.001);i,j=u.astype(int),v.astype(int);u,v=u-i,v-j
        out[m]=(H[j,i]*(1-u)+H[j,i+1]*u)*(1-v)+(H[j+1,i]*(1-u)+H[j+1,i+1]*u)*v
    return out,inn
px=np.r_[x,x+.5,x-.5,x,x];pz=np.r_[z,z,z,z+.5,z-.5];gy,inn=grid(px,pz)
mesh,cost,kind,piece=np.full(len(px),np.nan),np.full(len(px),np.inf),np.full(len(px),-1),np.zeros(len(px),int)
near,by=np.full(n,99.),np.full(n,-1);tops=[]
order=np.argsort(px);sx=px[order]
for tile in form['groups']:
    step=tile['step']
    for t in tile['tiles']:
        lv=next(l for l in t['levels'] if l);a,b=np.searchsorted(sx,[t['min'][0]-1.5,t['max'][0]+1.5]);c=order[a:b];c=c[(pz[c]>t['min'][2]-1.5)&(pz[c]<t['max'][2]+1.5)]
        if not len(c): continue
        o=base+lv['vertices'];V=(np.frombuffer(M[o:o+lv['vertexCount']*8],'<i2').reshape(-1,4)[:,:3].astype(float)+t['origin'])*step
        o=base+lv['attributes'];K=np.frombuffer(M[o:o+lv['vertexCount']*8],'u1').reshape(-1,8)[:,6]
        o=base+lv['indices'];F=np.frombuffer(M[o:o+lv['indexCount']*2],'<u2').reshape(-1,3).astype(int);own=np.repeat([r[0] for r in lv['ranges']],[r[2]//3 for r in lv['ranges']])
        T=V[F];tk=K[F[:,0]];up=np.cross(T[:,1]-T[:,0],T[:,2]-T[:,0])[:,1]>0;lo,hi=T.min(1),T.max(1);made=tk>17
        cells={}
        q=4.0;u,v=np.floor(px[c]/q).astype(int),np.floor(pz[c]/q).astype(int)
        for key in np.unique(np.c_[u,v],axis=0):
            m=c[(u==key[0])&(v==key[1])];X0,Z0=key*q;w=np.where(made,1.5,0)
            f=np.nonzero((lo[:,0]-w<=X0+q)&(hi[:,0]+w>=X0)&(lo[:,2]-w<=Z0+q)&(hi[:,2]+w>=Z0))[0]
            if not len(f): continue
            U=f[up[f]]
            if len(U):
                P=T[U];X,Z=px[m][:,None],pz[m][:,None];ax,az,bx,bz,ex,ez=P[:,0,0],P[:,0,2],P[:,1,0],P[:,1,2],P[:,2,0],P[:,2,2];D=(bz-ez)*(ax-ex)+(ex-bx)*(az-ez)
                s=((bz-ez)*(X-ex)+(ex-bx)*(Z-ez))/D;r=((ez-az)*(X-ex)+(ax-ex)*(Z-ez))/D;i,j=np.nonzero((s>=-1e-4)&(r>=-1e-4)&(s+r<=1.0001))
                y=s[i,j]*P[j,0,1]+r[i,j]*P[j,1,1]+(1-s[i,j]-r[i,j])*P[j,2,1];who=m[i];face=U[j]
                price=np.where(inn[who],np.abs(y-gy[who]),1e4-y)
                for w_ in np.argsort(-price):
                    a_=who[w_]
                    if price[w_]<=cost[a_]: cost[a_],mesh[a_],kind[a_],piece[a_]=price[w_],y[w_],tk[face[w_]],own[face[w_]]
                first=who<n;tops.append(np.c_[who[first],y[first],made[face[first]]])
            B=f[made[f]];mm=m[m<n]
            if len(B) and len(mm):
                P=T[B];X,Z=x[mm][:,None],z[mm][:,None];best=np.full((len(mm),len(B)),99.);g=gy[mm][:,None];tall=(P[:,:,1].min(1)<g+2)&(P[:,:,1].max(1)>g+.05)
                for a_,b_ in ((0,1),(1,2),(2,0)):
                    dx,dz=P[:,b_,0]-P[:,a_,0],P[:,b_,2]-P[:,a_,2];l=np.maximum(dx*dx+dz*dz,1e-9);s=np.clip(((X-P[:,a_,0])*dx+(Z-P[:,a_,2])*dz)/l,0,1);best=np.minimum(best,np.hypot(X-P[:,a_,0]-s*dx,Z-P[:,a_,2]-s*dz))
                best[~tall]=99;e=best.argmin(1);v_=best[np.arange(len(mm)),e];w_=v_<near[mm];near[mm[w_]],by[mm[w_]]=v_[w_],own[B[e[w_]]]
lost=np.isnan(mesh);print('points without a surface',int(lost.sum()));mesh[lost]=gy[lost]
y=mesh[:n];east,south=mesh[n:2*n]-mesh[2*n:3*n],mesh[3*n:4*n]-mesh[4*n:]
jump=np.maximum(abs(mesh[n:2*n]+mesh[2*n:3*n]-2*y),abs(mesh[3*n:4*n]+mesh[4*n:]-2*y));kind=kind[:n];fall=np.maximum(abs(east),abs(south))
if arg.check:
    ey=A['y'] if stride==24 else gy[:n];d=ey-y;print('seat against the drawn ground: over 0.1 m',int((abs(d)>.1).sum()),'float',int((d>.1).sum()),'sunk',int((d<-.1).sum()),'worst',d.max().round(2),d.min().round(2))
tops=np.concatenate(tops);i=tops[:,0].astype(int);e=tops[:,1]-y[i];over=np.zeros(n,bool);over[i[(e>.3)&(e<np.minimum(h[i],20))&(inn[i]|(tops[:,2]>0))]]=True
wood=np.isin(k,[0,1,2,3,4,5,6,7,8,9,19])|((k==10)&(h>4.6));wet=np.isin(k,[10,18,23]);tree=wood
plan=json.load(open(arg.round/'plan.json'));water=json.load(open(arg.round/'water.json'))
def line(q):
    q=np.array([p[:2] for p in q],float);out=np.full(n,99.)
    for a,c in zip(q[:-1],q[1:]):
        lo,hi=np.minimum(a,c)-10,np.maximum(a,c)+10;i=np.nonzero((x>lo[0])&(x<hi[0])&(z>lo[1])&(z<hi[1]))[0]
        if len(i): v=c-a;t=np.clip(((x[i]-a[0])*v[0]+(z[i]-a[1])*v[1])/((v*v).sum() or 1),0,1);out[i]=np.minimum(out[i],np.hypot(x[i]-a[0]-t*v[0],z[i]-a[1]-t*v[1]))
    return out
bad=np.zeros(n,bool);why={}
def drop(name,m):
    global bad
    m=m&~bad;why[name]=int(m.sum());bad=bad|m
    if m.any(): print(f'{name}: {int(m.sum())}, trees {int((m&tree).sum())}',[(KN[k[i]],round(float(h[i]),1),round(x[i],1),round(z[i],1)) for i in np.nonzero(m)[0][:4]])
for q in ('cliff','slab','road','bed_deep','snow','cut'): drop('on '+q,kind==code[q])
drop('on bed_shallow',(kind==code['bed_shallow'])&~wet)
drop('on or in something built',(kind>17)|(near<np.where(wood,.5,.2)));drop('something built or rock over it',over);drop('too steep',fall>=1.09)
road=np.full(n,99.)
for r in plan['roads']: road=np.minimum(road,line(r['points'])-r['width']/2)
drop('plan road',road<np.where(wood,1.4,.5));lane=np.full(n,99.)
for w in front['lanes']: lane=np.minimum(lane,line(w['stations'])-w['clear_width']/2)
drop('machine lane',lane<np.where(wood,1,.3));way=np.full(n,99.)
for w in front['ways']: way=np.minimum(way,line(w['stations']))
drop('way on foot',way<np.where(wood,.9,.6));stream=np.full(n,99.)
for s in water['streams'].values():
    for p in s['points']: i=np.nonzero((abs(x-p['x'])<9)&(abs(z-p['z'])<9))[0];stream[i]=np.minimum(stream[i],np.hypot(x[i]-p['x'],z[i]-p['z'])-(p['left']+p['right'])/2)
drop('stream',stream<np.where(wet&~wood,-.1,.3))
def inside(o):
    o=np.array(o,float);r=np.zeros(n,bool)
    for a,c in zip(o,np.roll(o,-1,0)):
        with np.errstate(all='ignore'): r^=((a[1]>z)!=(c[1]>z))&(x<(c[0]-a[0])*(z-a[1])/(c[1]-a[1])+a[0])
    return r
pool=np.zeros(n,bool)
for s in water['still']: pool|=inside(s['outline'])
for s in water.get('bogs',[]): pool|=inside(s['soft'])
drop('pool or bog',pool&(k!=18));site=(arg.round/'site/Site.swift').read_text()
def table(name): return re.search(r'static let '+name+r'\b.*?\n    \]',site,re.S).group(0)
def round_(name,list_):
    m=np.zeros(n,bool)
    for a,c,r in list_: m|=np.hypot(x-a,z-c)<r+np.where(wood,.8,0)
    drop(name,m)
round_('machine place',[(float(a),float(c),5) for a,c in re.findall(r'Spot\((-?[\d.]+), (-?[\d.]+)\)',table('machines'))]+[(s['at'][0],s['at'][2],{'stone':6}.get(s['machine'],4)) for s in front['stands']])
round_('tent',[(float(a),float(c),float(r)+.2) for a,c,r in re.findall(r'Spot\((-?[\d.]+), (-?[\d.]+)\), (?:radius: )?([\d.]+)',table('camp'))])
starts=[(float(a),float(c),.8) for a,c in re.findall(r'Spot\((-?[\d.]+), (-?[\d.]+)\)',table('starts'))];m=np.zeros(n,bool)
for a,c,r in starts: m|=np.hypot(x-a,z-c)<r
drop('starting place',m&(h>1.6));m=np.zeros(n,bool)
for l in open(arg.round/'world.places'):
    t=l.split();r={'door':1.6,'gate':2,'stair':1.2,'ladder':1.2,'landing':1.2,'step':1,'stand':.8,'opening':1,'bridge':1.5,'cave':.9,'hatch':1.2,'well':1.5}.get(t[0])
    if r: m|=(np.hypot(x-float(t[2]),z-float(t[4]))<r)&(abs(y-float(t[3]))<2.5)
drop('door, stair, stand, well, cave',m)
keep=~bad;out=np.zeros(int(keep.sum()),new)
for f in old.names: out[f]=A[f][keep]
out['x'],out['z']=x[keep],z[keep]
out['y'],out['e'],out['n']=y[keep],np.round(np.clip(east,-3,3)[keep]*1000),np.round(np.clip(south,-3,3)[keep]*1000)
print('left out',int(bad.sum()),'trees',int((bad&tree).sum()),'inner',int((bad&inn[:n]).sum()),'kept',len(out),'uneven foot > .3 m',int((jump[keep]>.3).sum()));print({KN[i]:int(c) for i,c in enumerate(np.bincount(k[keep],minlength=25))})
if not arg.check: arg.out.parent.mkdir(parents=True,exist_ok=True);arg.out.write_bytes(b'VWOODS01'+np.array([len(out),24],'<u4').tobytes()+out.tobytes()+form['site'].encode().ljust(16,b'\0'))
