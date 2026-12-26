import json,sys,os,subprocess,collections
import numpy as np
HERE=os.path.dirname(os.path.abspath(__file__)); R=sys.argv[1]; OUT=sys.argv[2]; EXTRA=sys.argv[3] if len(sys.argv)>3 else None
P=json.load(open(R+'/plan.json')); C=np.array([0,-50.]); names=[]; eyes=[]; marks=[]; sets=[]; info={}
def gid(n):
    if n not in names: names.append(n)
    return names.index(n)
def eye(kind,group,x,y,z,nx=0,nz=0,fr=None): eyes.append((kind,gid(group),x,y,z,nx,nz,*(fr or (x,y,z))))
def put(s,x,z,lift=1.0,far=80,mode=0,top=300,floor=-999,**k):
    if s not in sets: sets.append(s)
    marks.append((sets.index(s),len(marks),x,z,lift,far,mode,top,0,floor)); info[len(marks)-1]=dict(set=s,x=x,z=z,**k)
def legs(k,step):
    q=P['walls'][k]; L=np.array(q['line'],float)
    for n in range(len(L)-1):
        a,b=L[n],L[n+1]; d=np.hypot(*(b-a)); t=(b-a)/d; m=np.array([t[1],-t[0]]); c=C if k in '012345' else (np.array([0,-70.]) if k in('7','8','9','10') else np.array([0,-200.])); m=m if m@((a+b)/2-c)>0 else -m
        for s in np.arange(step/2,d,step): yield n,a+t*s,m,q['walk'][n],q['thick']/2
towers={t['name']:t for t in P['towers'].values()}
for l in open(R+'/world.places'):
    q=l.split()
    if q[0]!='slit' or 'blocked' in q[1] or 'drop' in q[1] or 'murder' in q[1] or q[-1]=='farm': continue
    x,y,z,nx,nz=map(float,q[2:7]); tall=float(q[8]) if len(q)>8 else .5; near=min(towers.values(),key=lambda t:np.hypot(t['at'][0]-x,t['at'][1]-z)); d=np.hypot(near['at'][0]-x,near['at'][1]-z)
    g=near['name'] if d<near['radius']+1.2 else next((n for n in('Crown gate','West gate','East gate','Pass gate','Water gate','West ramp','East ramp') if q[1].startswith(n.replace(' ','_'))),q[1].split('_')[0]+' '+q[-1])
    eye(0,g,x+nx*.45,y+min(.35,tall*.5),z+nz*.45,nx,nz)
for k in P['walls']:
    for n,p,m,y,h in legs(k,.5):
        eye(1,'wall %s leg %d'%(k,n),p[0]+m[0]*(h-.65),y+1.5,p[1]+m[1]*(h-.65))
    for n,p,m,y,h in legs(k,1.0):
        a=p+m*(h+.3); b=p+m*(h-.65); eye(2,'wall %s leg %d'%(k,n),a[0],y+1.35,a[1],fr=(b[0],y+1.5,b[1]))
for t in towers.values():
    for a in np.arange(0,2*np.pi,np.pi/16):
        c,s=np.cos(a),np.sin(a); r=t['radius']; x,z=t['at']
        eye(1,t['name'],x+c*(r-.65),t['top']+1.5,z+s*(r-.65)); eye(2,t['name'],x+c*(r+.3),t['top']+1.35,z+s*(r+.3),fr=(x+c*(r-.65),t['top']+1.5,z+s*(r-.65)))
for l in open(R+'/world.places'):
    q=l.split()
    if q[0]!='walk' or q[-1]!='gates': continue
    x,y,z,nx,nz,wide,deep=map(float,q[2:9]); g=q[1].split('_')[0]+' '+q[1].split('_')[1]+' top'
    for o in np.arange(-wide/2+.4,wide/2-.3,.5):
        for f in (deep/2-.65,deep/2-.3): eye(1,g,x+nx*f-nz*o,y+1.5,z+nz*f+nx*o)
        a=deep/2+.35; eye(2,g,x+nx*a-nz*o,y+1.35,z+nz*a+nx*o,fr=(x-nz*o,y+1.5,z+nx*o))
g=P['great_tower']; hx,hz=g['size'][0]/2,g['size'][1]/2
for a in np.arange(0,2*np.pi,np.pi/16):
    c,s=np.cos(a),np.sin(a); f=min(hx/max(abs(c),1e-6),hz/max(abs(s),1e-6)); eye(1,'Great tower',g['at'][0]+c*(f-.7),g['top']+1.5,g['at'][1]+s*(f-.7))
if EXTRA:
    for e in json.load(open(EXTRA)): 
        for a in np.radians(np.arange(e.get('a0',0),e.get('a1',360),e.get('da',15))):
            c,s=np.cos(a),np.sin(a); eye(3 if e['kind']=='loop' else 1,'NEW '+e['name'],e['x']+c*(e['r']+.1),e['y'],e['z']+s*(e['r']+.1),c,s)
for k in '012345':
    for n,p,m,y,h in legs(k,1.0):
        for d in (.8,2.0,4.0): q=p+m*(h+d); put('foot %.1f'%d,q[0],q[1],1.0,80,1,y-1.5,wall=k,leg=n,walk=y,nx=m[0],nz=m[1])
for k in ('6','7','8','9','10'):
    for n,p,m,y,h in legs(k,1.0): q=p+m*(h+1.0); put('inner foot',q[0],q[1],1.0,80,1,y-1.5,wall=k,leg=n,walk=y,nx=m[0],nz=m[1])
def along(L,step):
    L=np.array(L,float)
    for a,b in zip(L,L[1:]):
        d=np.hypot(*(b-a)[:2]); m=np.array([-(b-a)[1],(b-a)[0]])/d
        for s in np.arange(0,d,step): yield a+(b-a)*s/d,m
for p,m in along(P['ditch'],2):
    for o in (-3,0,3): put('north ditch',p[0]+m[0]*o,p[1]+m[1]*o,1.0,80)
for r in P['roads']:
    for p,m in along([q[:2] for q in r['points']],3):
        if np.hypot(p[0]-C[0],p[1]-C[1])<150: put('road '+r['name'],p[0],p[1],1.3,100)
if os.path.exists(OUT+'/front.json'):
    for d in json.load(open(OUT+'/front.json'))['ditches']:
        for p,m in along(d['line'],1.5): put('new ditch '+d['name'],p[0],p[1],1.0,60)
ring=np.array(P['ring'],float)
gx,gz=np.meshgrid(np.arange(-150,152,4.),np.arange(-196,120,4.)); q=np.c_[gx.ravel(),gz.ravel()]; ins=np.zeros(len(q),bool); dist=np.full(len(q),1e9)
for u,v in zip(ring,np.roll(ring,-1,0)):
    cond=((u[1]>q[:,1])!=(v[1]>q[:,1])); xs=(v[0]-u[0])*(q[:,1]-u[1])/((v[1]-u[1]) or 1e-9)+u[0]; ins^=cond&(q[:,0]<xs); w=v-u; t=np.clip(((q-u)@w)/(w@w),0,1); dist=np.minimum(dist,np.hypot(*(q-u-t[:,None]*w).T))
if not EXTRA:
    for (x,z),d in zip(q[(~ins)&(dist>5)&(dist<90)],dist[(~ins)&(dist>5)&(dist<90)]): put('ground',x,z,1.6,160,dist=float(d))
f=OUT+'/blind.in'; open(f,'w').write('\n'.join(['E '+' '.join('%g'%v if isinstance(v,float) else str(v) for v in e) for e in eyes]+['T '+' '.join('%g'%v if isinstance(v,float) else str(v) for v in m) for m in marks])+'\n')
json.dump(dict(names=names,sets=sets,info=info),open(OUT+'/blind.key.json','w')); print(len(eyes),'eyes',len(marks),'targets',len(names),'groups')
