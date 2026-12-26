import json,sys,numpy as np
from pathlib import Path
from scipy.ndimage import gaussian_filter,distance_transform_edt
from scipy.spatial import cKDTree
from PIL import Image,ImageDraw
import argparse
ap=argparse.ArgumentParser()
ap.add_argument('--round',type=Path,required=True);ap.add_argument('--plants',type=Path,required=True);ap.add_argument('--rules',type=Path,required=True);ap.add_argument('--out',type=Path,required=True)
ap.add_argument('--front',type=Path);ap.add_argument('--trees',type=Path)
arg=ap.parse_args();ground,plants,out=arg.round,arg.plants,arg.out;rules=json.load(open(arg.rules));front=json.load(open(arg.front)) if arg.front else {}
from scipy.ndimage import map_coordinates
rng=np.random.default_rng(149)
M=np.memmap(ground/'world.form','u1','r');size=int(np.frombuffer(M[8:12],'<u4')[0]);form=json.loads(bytes(M[12:12+size]));base=(12+size+15)//16*16
def table(g,name,kind='u1'):
    n=g['columns']*g['rows'];a=base+g[name];return np.frombuffer(M[a:a+n*np.dtype(kind).itemsize],kind).reshape(g['rows'],g['columns'])
g0,g1=form['ground'],form.get('outer')
W,H,X0,Z0=g0['columns'],g0['rows'],g0['x0'],g0['z0'];assert g0['step']==.5
G=table(g0,'heights','<f4').astype(float);K=table(g0,'kinds');depth=table(g0,'depth')*.05
print('outer',g1 and {k:g1[k] for k in ('x0','z0','step','columns','rows')});print('kinds',{form['kinds'][i]:int(c) for i,c in zip(*np.unique(K,return_counts=True))})
t0=ground/'relief-trod.u8';trod=np.fromfile(t0,'u1').reshape(H,W) if t0.exists() and t0.stat().st_size==W*H else np.zeros((H,W),'u1')
plan=json.load(open(ground/'plan.json'));water=json.load(open(ground/'water.json'))
XX,ZZ=np.meshgrid(np.arange(W)/2+X0,np.arange(H)/2+Z0)
def px(p): return ((p[0]-X0)*2,(p[1]-Z0)*2)
def gap(lines):
    im=Image.new('L',(W,H));d=ImageDraw.Draw(im)
    for q in lines: d.line([px(p) for p in q],fill=1,width=1)
    return distance_transform_edt(np.array(im)==0)*.5
walls=[v['line'] for v in list(plan['walls'].values())[:6]]
wall=gap(walls)
im=Image.new('L',(W,H));d=ImageDraw.Draw(im)
q=walls[0]+[]
rest=walls[1:]
while rest:
    ends=[(np.hypot(*(np.subtract(q[-1],r[e]))),i,e) for i,r in enumerate(rest) for e in (0,-1)]
    _,i,e=min(ends);r=rest.pop(i);q+=r if e==0 else r[::-1]
d.polygon([px(p) for p in q],fill=1);inside=np.array(im)>0
road=np.full((H,W),99.)
for r in plan['roads']: road=np.minimum(road,gap([[(p[0],p[1]) for p in r['points']]])-r['width']/2)
stream=np.full((H,W),99.)
for s in water['streams'].values():
    pts=s['points'];m=np.zeros((H,W),bool)
    for p in pts:
        w=(p['left']+p['right'])/2
        j,i=int(round((p['z']-Z0)*2)),int(round((p['x']-X0)*2))
        a=slice(max(0,j-24),j+25),slice(max(0,i-24),i+25)
        stream[a]=np.minimum(stream[a],np.hypot(XX[a]-p['x'],ZZ[a]-p['z'])-w)
house=np.full((H,W),99.)
for b in plan['buildings'].values():
    c,s=np.cos(b['turn']),np.sin(b['turn']);dx,dz=XX-b['at'][0],ZZ-b['at'][1]
    u=np.maximum(np.abs(dx*c+dz*s)-b['size'][0]/2,0);v=np.maximum(np.abs(-dx*s+dz*c)-b['size'][1]/2,0);house=np.minimum(house,np.hypot(u,v))
gy,gx=np.gradient(gaussian_filter(G,1),.5);slope=np.degrees(np.arctan(np.hypot(gx,gy)))
bogs=np.zeros((H,W),bool)
for b in water.get('bogs',[]):
    im=Image.new('L',(W,H));ImageDraw.Draw(im).polygon([px(p) for p in b['soft']],fill=1);bogs|=np.array(im)>0
names=['cliff','slab','broken','boulders','coarse_scree','fine_scree','gravel','soil','turf','brush','forest','mud','bog','road','bed_shallow','bed_deep','snow','cut']
code={n:i for i,n in enumerate(names)}
hard=np.isin(K,[code[n] for n in ('cliff','slab','fine_scree','road','bed_shallow','bed_deep','snow','cut')])|(K>17)
bad=hard|inside|(house<.8)|bogs|(wall<2)
def area(o):
    im=Image.new('L',(W,H));ImageDraw.Draw(im).polygon([px(p) for p in o],fill=1);return np.array(im)>0
place=np.zeros((H,W),bool)
for q in rules['neglected']: place|=area(q['outline'])
cover=[q for q in rules.get('covered',[])]+[[(t[0],t[1]) for t in w['stations'][::4]] for w in front.get('ways',[]) if 'covered' in w['id']]
way=gap(cover) if cover else np.full((H,W),999.)
path=gap([[(t[0],t[1]) for t in w['stations'][::4]] for w in front['ways']]) if front.get('ways') else np.full((H,W),99.)
lane=np.full((H,W),99.)
for w in front.get('lanes',[]): lane=np.minimum(lane,gap([[(t[0],t[1]) for t in w['stations'][::4]]])-w['clear_width']/2)
moss=[n for n in ('forest','brush') if n in code];living=np.isin(K,[code[n] for n in moss])
def noise(r):
    a=gaussian_filter(rng.standard_normal((H,W)),r*2);return a/a.std()
rec=np.dtype([(n,'<f4') for n in 'x y z height spread lean toward age girth bare flag flagTo slope slopeTo'.split()]+[('seed','<u4'),('kind','u1'),('was','u1'),('state','u1'),('thicket','u1')])
P=np.fromfile(plants,rec);P=P[P['kind']!=17]
X1,Z1=X0+(W-1)/2,Z0+(H-1)/2;kept=(P['x']>X0+.5)&(P['x']<X1-.5)&(P['z']>Z0+.5)&(P['z']<Z1-.5);near=kept.copy()
wood_kinds={'spruce_wood':0,'spruce_open':0,'pine_wood':1,'birch':3,'alder':5,'oak_young':7,'oak_old':7};spread_of={0:.17,1:.21,3:.27,5:.28,7:.32}
if arg.trees:
    T=json.load(open(arg.trees));T=T if isinstance(T,list) else T['trees'];high={w['id']:w['height'] for w in front.get('woods',[])}
    tx,tz,tk,ts=(np.array([t[c] for t in T]) for c in (0,1,2,3));tk=np.array([wood_kinds[c] for c in tk]);th=np.array([high.get(t[4],11) for t in T])*ts.astype(float)*np.where(tk==0,1.15,1)
    grown=~np.isin(P['kind'],[11,12,13,14,15,16,18,20,21]);t=cKDTree(np.c_[tx,tz]);zone=t.query(np.c_[P['x'],P['z']])[0]<rules['trees_reach'];front_zone=P['z']>front.get('from_z',150)
    near_old=P[grown&(zone|front_zone)&kept];P=P[~(grown&(zone|front_zone)&kept)];kept=(P['x']>X0+.5)&(P['x']<X1-.5)&(P['z']>Z0+.5)&(P['z']<Z1-.5);near=kept
else: tx=tz=th=np.zeros(0);tk=np.zeros(0,int)
A=P[near]
hol=gaussian_filter(G,16)-gaussian_filter(G,2);hol2=gaussian_filter(G,50)-gaussian_filter(G,8);n=.6*noise(5)+.8*noise(14)
damp=np.isin(K,[code['mud'],code['bog']]);rocky=np.isin(K,[code['broken'],code['boulders'],code['coarse_scree']]);bank=(gaussian_filter(G,6)-G)>.12
stumps=np.zeros((H,W));q=A[A['kind']==20];np.add.at(stumps,(((q['z']-Z0)*2).astype(int),((q['x']-X0)*2).astype(int)),1);stumps=gaussian_filter(stumps,10)*400
hi=np.clip((G-45)/60,0,1)
S=-2.6+n+2.2*np.clip(hol/.6,-1,1.3)+np.clip(hol2/1.5,-.7,1)+1.6*np.exp(-(np.maximum(stream,0)/6)**2)+1.2*damp
S+=1.1*rocky*(slope<33)+((slope>26)&(slope<=42))+np.clip(stumps,0,1.2)+.5*np.clip(depth-.3,0,1)-1.2*((slope<8)&(hol<.1)&(wall<110))
S-=4.2*np.clip((60-wall)/15,0,1)*~place;S[place]+=2.2
fill=(wall>62)&(depth>.15)&(slope<=42)&((slope>8)|(hol>.1)|(wall>120));S[fill]=np.maximum(S[fill]+1.3,-.9+n[fill])
S-=1.0*np.clip((wall-170)/60,0,1);S[way<14]+=.6;S[~(damp|(stream<5)|(depth>=.15)|rocky|bank|(hol>.12))]=-9;S[bad|(slope>42)]=-9
if 'willow_thicket' in front:
    q=front['willow_thicket'];line=[(t[0],t[1]) for w in front['ways'] if w['id']==q['along'] for t in w['stations'] if q['z'][0]<=t[1]<=q['z'][1]];g=gap([line]);thicket=(g>1.2)&(g<5)&(gap(walls)<distance_transform_edt(np.ones((1,1)))[0,0]+9999);S[thicket&~bad]=2.5
else: thicket=np.zeros((H,W),bool)
chance=.15/(1+np.exp(-1.7*S));chance[S<-8]=0;cared=(way<14)|place|thicket;free=~cared;chance[free]*=min(1,max(0,rules['bushes']-chance[cared].sum())/chance[free].sum())
jj,ii=np.nonzero(rng.random((H,W))<chance);r=rng.random(len(ii));u=rng.random(len(ii))
def at(m): return m[jj,ii]
wet=(at(stream)<4)|at(damp)|at(thicket);k=np.full(len(ii),22);k[r<.42]=24;k[r<.26]=12;k[r<.14]=11;m=(at(slope)>26)&(r>.55);k[m]=4
m=at(rocky);k[m&(r<.5)]=14;k[m&(r>=.5)&(r<.75)]=16;m=at(stumps)>.35;k[m&(r>.5)]=3;k[m&(r<.3)]=16
k[wet&(r<.55)]=10;k[wet&(r>=.55)]=23;k[at(thicket)]=10;m=at(hi)>.35+.3*u;k[m&(r<.5)]=15;k[m&(r>=.5)&(r<.8)]=14;k[m&(r>=.8)]=24
size={10:(1.6,3.6,.36),23:(.8,1.2,.55),22:(1.0,1.4,.75),12:(1.8,3.2,.5),11:(2.0,3.6,.38),16:(.8,1.3,1.1),3:(2.0,4.5,.28),4:(1.6,3.4,.28),14:(.8,1.6,.65),15:(.7,1.4,1.15),24:(.5,.8,.8)}
lo,hii,wd=(np.array([size[c][q] for c in k]) for q in range(3));bh=(lo+(hii-lo)*rng.random(len(k))**1.3)*(1-.45*at(hi));bh=np.where(at(thicket),front.get('willow_thicket',{}).get('height',2.5)*(.85+.3*u),bh);bs=bh*wd*(.8+.4*rng.random(len(k)))
bx,bz=XX[jj,ii]+rng.random(len(k))*.5-.25,ZZ[jj,ii]+rng.random(len(k))*.5-.25
x=np.r_[A['x'],tx,bx];z=np.r_[A['z'],tz,bz];h=np.r_[A['height'],th,bh];s=np.r_[A['spread'],th*np.array([spread_of[c] for c in tk]) if len(tk) else [],bs];k=np.r_[A['kind'],tk,k].astype(int)
new=np.r_[np.zeros(len(A)+len(tx),bool),np.ones(len(bx),bool)];fixed=np.r_[np.zeros(len(A),bool),np.ones(len(tx),bool),np.zeros(len(bx),bool)]
print('bushes grown by rule',len(bx),'trees from the plants file',len(A),'from the front plan',len(tx))
i,j=np.round((x-X0)*2).astype(int),np.round((z-Z0)*2).astype(int)
ok=(i>=0)&(i<W)&(j>=0)&(j<H);x,z,h,s,k,fixed,i,j=(v[ok] for v in (x,z,h,s,k,fixed,i,j));rank=np.where((way[j,i]<14)|place[j,i]|fixed|thicket[j,i],1,np.where((slope[j,i]>14)|(G[j,i]>30),2,3))
low=np.isin(k,[11,12,13,14,15,16,22,23,24])|((k==10)|(k==3)|(k==4))&(h<4.6)
dead=np.isin(k,[20,21]);wood=~low&~dead
b=bad[j,i];why={}
def drop(name,m):
    global b
    why[name]=int((m&~b).sum());b=b|m
why['kind, inside, house, bog']=int(b.sum())
drop('slope',(slope[j,i]>np.where(wood,46,42)))
drop('road',np.minimum(road[j,i],lane[j,i])<np.where(wood,1.4,.5));drop('way',path[j,i]<np.where(wood,.9,.6))
drop('path',(trod[j,i]>90)&(np.where(wood,1,1)>0))
drop('water',stream[j,i]<np.where(np.isin(k,[10,18,23]),.1,.5))
rocky=np.isin(K[j,i],[2,3,4]);drop('thin soil',(depth[j,i]<.15)&~rocky)
strip=(wall[j,i]+6*np.sin(x*.083+z*.037)+4*np.sin(x*.21-z*.17+2)<60)&~place[j,i]
cut=strip&wood&~b;k=np.where(cut,20,k);s=np.where(cut,np.clip(h*.045,.18,.5),s);h=np.where(cut,.25+.35*((np.arange(len(h))*.618)%1),h)
drop('fallen in the strip',strip&(k==21))
short=strip&low;keep=((np.arange(len(h))*.754877)%1)<.55
drop('strip thinned',short&~keep);h=np.where(short,np.minimum(h,.30+.18*((np.arange(len(h))*.569)%1)),h);s=np.where(short,np.minimum(s,.55),s)
close=(wall[j,i]<10)&low&(h>.5);drop('last 10 m',close)
m=~b;x,z,h,s,k,rank,fixed=(v[m] for v in (x,z,h,s,k,rank,fixed))
order=np.argsort(-h);t=cKDTree(np.c_[x,z]);gone=np.zeros(len(x),bool);big=~np.isin(k,[11,12,13,14,15,16,20,21,22,23,24])&(h>5)
for a in order:
    if gone[a] or not big[a]: continue
    for c in t.query_ball_point((x[a],z[a]),1.3):
        if c!=a and big[c] and h[c]<=h[a] and not fixed[c]: gone[c]=True
why['trunks closer than 1.3 m']=int(gone.sum());x,z,h,s,k,rank=(v[~gone] for v in (x,z,h,s,k,rank))
F=P[~near&~np.isin(P['kind'],[16,18,20,21])&(P['height']>1.6)]
u,v=np.clip(np.round((F['x']-g1['x0'])/g1['step']).astype(int),0,g1['columns']-1),np.clip(np.round((F['z']-g1['z0'])/g1['step']).astype(int),0,g1['rows']-1)
Ko=table(g1,'kinds')[v,u];stay=~np.isin(Ko,[code[n] for n in ('cliff','slab','fine_scree','road','bed_shallow','bed_deep','snow')]);print('far left out by kind',int((~stay).sum()));F=F[stay]
if len(tx):
    out_of=(tx<=X0+.5)|(tx>=X1-.5)|(tz<=Z0+.5)|(tz>=Z1-.5);box=rules['front_box'];old=(np.abs(F['x'])<box[0])&(F['z']>Z1-.5)&(F['z']<box[1]);print('front trees beyond the inner ground',int(out_of.sum()),'old ones there taken out',int(old.sum()));F=F[~old]
else: out_of=np.zeros(0,bool)
fx,fz,fh,fs,fk=F['x'],F['z'],F['height'],F['spread'],F['kind'].astype(int)
if len(tx): fx,fz,fh,fs,fk=np.r_[fx,tx[out_of]],np.r_[fz,tz[out_of]],np.r_[fh,th[out_of]],np.r_[fs,(th*np.array([spread_of[c] for c in tk]))[out_of]],np.r_[fk,tk[out_of]]
x,z,h,s,k,rank=np.r_[x,fx],np.r_[z,fz],np.r_[h,fh],np.r_[s,fs],np.r_[k,fk],np.r_[rank,np.r_[np.full(len(F),3),np.ones(len(fx)-len(F),int)]]
o=np.lexsort((np.floor(x/48),np.floor(z/48)))
a=np.zeros(len(x),np.dtype([('x','<f4'),('z','<f4'),('h','<u2'),('s','<u2'),('k','u1'),('r','u1'),('q','<u2')]))
a['x'],a['z'],a['h'],a['s'],a['k'],a['r']=x[o],z[o],np.clip(h[o]*100,1,65535),np.clip(s[o]*100,1,65535),k[o],rank[o];a['q']=np.random.default_rng(7).integers(0,65536,len(x))
out.write_bytes(b'VWOODS01'+np.array([len(a),16],'<u4').tobytes()+a.tobytes())
inn=len(x)-len(fx)
print('written',len(a),'near',inn,'far',len(fx),'bytes',out.stat().st_size);print('left out',why,'cut to stumps',int(cut.sum()))
label=[q['name'] for q in json.load(open(plants.with_suffix('.json')))['kinds']]+['bracken','sedge','tallgrass']
print({label[c]:(int((k[:inn]==c).sum()),int((fk==c).sum())) for c in range(25)});print('rank',np.bincount(rank[:inn]))
im=Image.fromarray(np.stack([np.clip(128+gx*90,0,255)]*3,-1).astype('u1'));d=ImageDraw.Draw(im);tone={0:(20,120,40),1:(40,150,60),3:(230,210,140),20:(200,120,60)}
for w in walls: d.line([px(p) for p in w],fill=(255,40,40),width=4)
for X,Z,Hh,Kk,Rk in zip(x[:inn],z[:inn],h[:inn],k[:inn],rank[:inn]):
    c=tone.get(int(Kk),(90,190,230) if Hh<4.6 else (60,140,90));u,v=px((X,Z));r=1 if Hh<4.6 else 2;d.ellipse([u-r,v-r,u+r,v+r],fill=c)
im.save(out.with_suffix('.png'))
