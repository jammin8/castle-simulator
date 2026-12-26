import json,sys,collections
import numpy as np
D=sys.argv[1]; key=json.load(open(D+'/blind.key.json')); N=key['names']; S=key['sets']; I=key['info']; T=collections.defaultdict(list)
for l in open(D+'/blind.out'):
    a,b,c,d=l.split('|'); q=a.split(); i=I[q[1]]; T[S[int(q[0])]].append(dict(i,y=float(q[3]),slit=[int(v) for v in b.split()],walk=[int(v) for v in c.split()],lean=[int(v) for v in d.split()]))
for s in list(T):
    lost=[r for r in T[s] if r['y']<-900]; T[s]=[r for r in T[s] if r['y']>=-900]
    if lost: print('NO GROUND under %d of %d places of %s, left out of the count, first at (%.0f, %.0f)'%(len(lost),len(lost)+len(T[s]),s,lost[0]['x'],lost[0]['z']))
def runs(rows,bad,gap=1):
    out=[];a=None;last=None
    for k,r in enumerate(rows):
        if bad(r):
            if a is None: a=k
            last=k
        elif a is not None and k-last>gap: out.append((a,last)); a=None
    if a is not None: out.append((a,last))
    return out
shoot=lambda r:set(r['slit'])|set(r['walk']); see=lambda r:shoot(r)|set(r['lean'])
if len(sys.argv)>2 and sys.argv[2]=='cure':
    new={i for i,n in enumerate(N) if n.startswith('NEW')}
    for s,rows in T.items():
        a=sum(len(shoot(r)-new)==0 for r in rows); b=sum(len(shoot(r))==0 for r in rows); c=sum(len(shoot(r)-new)<2 for r in rows); d=sum(len(shoot(r))<2 for r in rows)
        if c!=d or a!=b: print('%-22s of %4d: nobody shoots %3d, with cures %3d; under two places %3d, with cures %3d'%(s,len(rows),a,b,c,d))
    every=[r for v in T.values() for r in v]
    for k,n in sorted(((sum(n in shoot(r) and len(shoot(r)-new)<2 for r in every),n) for n in new),reverse=True):
        if k<3: continue
        q=[r for r in every if n in shoot(r) and len(shoot(r)-new)<2 and r['set'] in('foot 0.8','foot 2.0','foot 4.0')]; w=collections.Counter('wall '+r['wall'] for r in q); print('  %3d %s; %s'%(k,N[n],', '.join('%s x %.0f..%.0f z %.0f..%.0f (%d)'%(a,min(r['x'] for r in q if 'wall '+r['wall']==a),max(r['x'] for r in q if 'wall '+r['wall']==a),min(r['z'] for r in q if 'wall '+r['wall']==a),max(r['z'] for r in q if 'wall '+r['wall']==a),c) for a,c in w.most_common(2))))
    for a,b in runs(T['foot 2.0'],lambda r:not shoot(r)):
        if b-a>=2: u,v=T['foot 2.0'][a],T['foot 2.0'][b]; print('  still nobody: %2d in a row (%.0f, %.0f) to (%.0f, %.0f), wall %s'%(b-a+1,u['x'],u['z'],v['x'],v['z'],u['wall']))
    sys.exit()
for s,rows in T.items():
    if s=='ground': continue
    n=len(rows); print('\n%s: %d places; nobody can shoot at %d (%d%%), only one place can at %d; nobody even sees by leaning out %d; no slit reaches %d'%(s,n,sum(not shoot(r) for r in rows),100*sum(not shoot(r) for r in rows)/n,sum(len(shoot(r))==1 for r in rows),sum(not see(r) for r in rows),sum(not r['slit'] for r in rows)))
    if s=='foot 0.8' or s=='foot 4.0': continue
    for word,bad in (('nobody',lambda r:not shoot(r)),('one',lambda r:len(shoot(r))==1)):
        for a,b in runs(rows,bad):
            if b-a+1>=(3 if s.startswith(('foot','inner')) else 2):
                u,v=rows[a],rows[b]; who=collections.Counter(N[g] for r in rows[a:b+1] for g in see(r)); print('  %-6s %3d in a row (%.0f, %.0f) to (%.0f, %.0f), y %.1f to %.1f%s; seen by %s'%(word,b-a+1,u['x'],u['z'],v['x'],v['z'],min(r['y'] for r in rows[a:b+1]),max(r['y'] for r in rows[a:b+1]),', wall '+u['wall'] if 'wall' in u else '',', '.join('%s %d'%w for w in who.most_common(3)) or 'nobody'))
g=T.get('ground',[])
if g:
    from collections import deque
    side=lambda x,z:'south' if z>-3 and abs(x)<z*1.2+62 else 'north' if z<-97 and abs(x)<(-97-z)*1.2+62 else 'west' if x<0 else 'east'
    for q in ('south','west','north','east'):
        r=[t for t in g if side(t['x'],t['z'])==q]
        for lo,hi in ((5,30),(30,60),(60,90)):
            k=[t for t in r if lo<=t['dist']<hi]; print('%-5s %2d to %2d m from the wall: %5d m2, nobody sees %3d%%, one place sees %3d%%, nobody can shoot %3d%%'%(q,lo,hi,len(k)*16,100*np.mean([not see(t) for t in k]),100*np.mean([len(see(t))==1 for t in k]),100*np.mean([not shoot(t) for t in k])))
    hid={(t['x'],t['z']):t for t in g if not see(t)}; rows=[]
    while hid:
        p,_=hid.popitem(); f=[p]; w=[p]
        while w:
            x,z=w.pop()
            for d in ((4,0),(-4,0),(0,4),(0,-4)):
                n=(x+d[0],z+d[1])
                if n in hid: hid.pop(n); w.append(n); f.append(n)
        a=np.array(f); rows.append((len(f)*16,*a.mean(0),a.min(0)[0],a.max(0)[0],a.min(0)[1],a.max(0)[1],min(t['dist'] for t in g if (t['x'],t['z']) in set(f)),side(*a.mean(0))))
    print('hidden grounds')
    for r in sorted(rows,reverse=True)[:26]: print('  %5d m2 round (%.0f, %.0f), x %.0f to %.0f, z %.0f to %.0f, nearest %.0f m to the wall, %s'%r)
