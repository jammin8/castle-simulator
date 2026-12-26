import json,sys,numpy as np
R,D,part=sys.argv[1:4]; P=json.load(open(R+'/plan.json')); C=np.array([0,-50.]); WHY=['','no ground','too tall','side slope','no room to stand','stone in the way']
if part=='make':
    f=open(D+'/ladders.in','w')
    for k in '0123456':
        q=P['walls'][k]; L=np.array(q['line'],float); c=C if k!='6' else np.array([0,-200.])
        for n in range(len(L)-1):
            a,b=L[n],L[n+1]; d=np.hypot(*(b-a)); t=(b-a)/d; m=np.array([t[1],-t[0]]); m=m if m@((a+b)/2-c)>0 else -m
            for s in np.arange(.25,d,.5): f.write('%f %f %f %f %f %f %d\n'%(*(a+t*s),*m,q['walk'][n],q['thick']/2,int(k)*10+n))
else:
    rows=[l.split() for l in open(D+'/ladders.out')]; import collections
    for k in range(7):
        r=[q for q in rows if int(q[2])//10==k]; good=[q for q in r if q[6]=='0']; why=collections.Counter(WHY[int(q[6])] or 'no slope that fits' for q in r if float(q[3])>90)
        print('wall %d: %.0f of %.0f m take a ladder; the rest: %s'%(k,sum(float(q[3])<90 for q in r)/2,len(r)/2,', '.join('%s %.0f m'%(a,b/2) for a,b in why.most_common())))
        a=None; bad=0
        for i,q in enumerate(r+[None,None,None]):
            ok=q is not None and float(q[3])<90
            if ok:
                if a is None: a=i
                last=i; bad=0
            elif a is not None:
                bad+=1
                if bad>2:
                    if last-a>=3: s=r[a:last+1]; g=[float(v[3]) for v in s if float(v[3])<90]; print('   %4.1f m from (%s, %s) to (%s, %s), rise %.1f to %.1f, foot %.1f to %.1f out'%((last-a+1)/2,s[0][0],s[0][1],s[-1][0],s[-1][1],min(g),max(g),min(float(v[4]) for v in s if float(v[3])<90),max(float(v[4]) for v in s if float(v[3])<90)))
                    a=None; bad=0
