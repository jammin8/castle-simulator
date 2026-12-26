import json,sys,numpy as np
from PIL import Image,ImageDraw
R,out=sys.argv[1:3]; P=json.load(open(R+'/plan.json')); N=json.load(open(sys.argv[3])); g=np.fromfile(R+'/inner.f32','<f4').reshape(1153,1025)
h=lambda x,z: float(g[int(round((z+312)*2)),int(round((x+256)*2))])
old={k:P['walls'][k]['line'] for k in P['walls']}; new={k:N['walls'].get(k,old[k]) for k in old}; thick={k:P['walls'][k]['thick'] for k in old}
T={k:dict(P['towers'][k]) for k in P['towers']}; T2={k:dict(v) for k,v in T.items()}
for k,v in N['towers'].items(): T2[k]['at']=v
G={k:v['at'] for k,v in P['gates'].items()}; G2=dict(G); G2.update(N['gates'])
for k in N['walls']:
    L=np.array(new[k],float); d=np.diff(L,axis=0); a=np.degrees(np.arctan2(d[:,1],d[:,0])); turn=(np.diff(a)+180)%360-180; c=np.array([0,-50.]) if k!='6' else np.array([0,-200.])
    print('wall',k,'lengths',[round(float(x),1) for x in np.hypot(*d.T)],'turns',[round(float(x)) for x in turn])
    for i in range(len(d)):
        t=d[i]/np.hypot(*d[i]); m=np.array([t[1],-t[0]]); m=m if m@((L[i]+L[i+1])/2-c)>0 else -m; row=[]
        for s in np.arange(1,np.hypot(*d[i]),2.):
            p=L[i]+t*s; base=h(*(p+m*thick[k]/2)); room=next((q for q in np.arange(0,8,.5) if base-h(*(p+m*(thick[k]/2+q)))>2.5),8); row.append('%.0f/%.1f'%(base,room))
        print('   leg',i,'ground at the outer face / rock left outside:',' '.join(row))
def cross(a,b,c,d):
    r=b-a; s=d-c; q=r[0]*s[1]-r[1]*s[0]
    if abs(q)<1e-9: return False
    u=((c-a)[0]*s[1]-(c-a)[1]*s[0])/q; v=((c-a)[0]*r[1]-(c-a)[1]*r[0])/q; return .002<u<.998 and 0<v<1
def places(W,TT,k,at):
    n=0; who=[]; target=np.array(at,float)
    for name,t in TT.items():
        if int(name)>10: continue
        c=np.array(t['at'],float); best=0
        for a in np.arange(0,360,30):
            u=np.array([np.cos(np.radians(a)),np.sin(np.radians(a))]); e=c+u*t['radius']*(1.0 if t['shape']!='square' else 1.05)
            v=target-e; l=np.hypot(*v)
            if l>45 or v@u/l<.7: continue
            if not any(cross(e,target,np.array(p,float),np.array(q,float)) for w,L in W.items() if w in '012345' for p,q in zip(L,L[1:])): best=1
        if best: who.append('%s %.0f m'%(t['name'],np.hypot(*(target-c))))
    return who
for k in ('0','1','2','3','5'):
    f=lambda G_,d: np.array(G_[k],float)+d
    d={'0':(0,4),'1':(0,4),'2':(0,4),'3':(-4,0),'5':(4,1)}[k]
    print(P['gates'][k]['name'],'| now:',', '.join(places(old,T,k,f(G,d))),'| new:',', '.join(places(new,T2,k,f(G2,d))))
for x in (-40,-30,-20,0,20,30,40,46):
    at=lambda L: float(np.interp(x,*np.array(L).T)); print('x %d: front to terrace wall now %.0f m, new %.0f m'%(x,at(old['0'])-at(old['6']),at(new['0'])-at(new['6'])))
s=9; X0,Z0=-66,-110; im=Image.new('RGB',(int(132*s),int(126*s)),'white'); D=ImageDraw.Draw(im); q=lambda p:((p[0]-X0)*s,(p[1]-Z0)*s)
for j in range(0,126*2):
    for i in range(0,132*2):
        y=h(X0+i/2,Z0+j/2); c=int(max(0,min(255,120+6*y))); D.rectangle([i*s/2,j*s/2,(i+1)*s/2,(j+1)*s/2],fill=(c,c,min(255,c+8)))
for k,L in old.items(): D.line([q(p) for p in L],fill=(235,150,120),width=int(thick[k]*s*.8))
for k,L in new.items(): D.line([q(p) for p in L],fill=(40,60,110),width=int(thick[k]*s),joint='curve')
for k,t in T2.items(): c,r=q(t['at']),t['radius']*s; D.ellipse([c[0]-r,c[1]-r,c[0]+r,c[1]+r],outline=(10,10,40),width=3)
for k,a in G2.items(): c=q(a); D.ellipse([c[0]-7,c[1]-7,c[0]+7,c[1]+7],fill=(200,30,30)); D.text((c[0]+9,c[1]-6),P['gates'][k]['name'],fill=(160,0,0))
for a,b in N['extra']: D.line([q(a),q(b)],fill=(40,120,60),width=12)
D.polygon([q(p) for p in N['tooth']],fill=(150,110,70)); im.save(out)
