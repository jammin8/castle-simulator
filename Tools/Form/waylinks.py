import json,re,sys
form=sys.argv[1]; name=sys.argv[2]; site=open(sys.argv[3]).read()
D=json.load(open(form+'/ways.json')); F={r['id']:r for r in json.load(open(f'{form}/walk/{name}.json'))['ways']}
Z={int(a):n for a,n in re.findall(r'Zone\(id: (\d+), name: "([^"]+)"',site)}
P=[(int(a),int(b),None if g=='nil' else int(g)) for a,b,g in re.findall(r'Path\(from: (\d+), to: (\d+), width: [\d.]+, pace: [\d.]+, gate: (\w+)',site)]
MAIN={(0,1):['west-road'],(0,2):['crown-road'],(0,3):['east-road'],(0,4):['mill-road'],(0,5):['sheep-track'],(1,5):['sheep-track'],(3,4):['mill-road'],(5,6):['sheep-track'],(6,7):['sheep-track'],(7,10):['sheep-track'],(4,8):['gully-path'],(8,9):['gully-path'],(9,10):['gully-path'],(1,11):['west-road'],(2,12):['crown-road'],(3,13):['east-road'],(6,11):['postern-path'],(8,13):['water-path'],(10,16):['pass-road'],(11,14):['west-ramp'],(13,15):['east-ramp'],(18,17):['keep-door'],(16,17):['keep-stair'],(5,19):['ridge-path'],(19,6):['shoulder-path'],(19,20):['ridge-path'],(20,7):['scree-path'],(20,10):['scree-traverse'],(4,21):['crag-path'],(21,9):['crag-stream-path']}
ALSO={(0,3):['sunk-lane'],(0,4):['terrace-edge','stream-bank'],(0,5):['till-bank','brook-wood','mine-way'],(1,5):['till-bank'],(5,6):['cabin-wood','squint'],(6,7):['rib-side'],(7,10):['burn-side'],(4,8):['stream-bed','east-bank'],(9,10):['white-lane'],(11,14):['west-walk'],(13,15):['east-walk'],(5,19):['cleave'],(19,20):['ice-channel','notch'],(4,21):['rooks-well'],(21,9):['dripping-stair']}
assert set(MAIN)|set(ALSO)<= {p[:2] for p in P}
back={}
for t,k in ((MAIN,'main'),(ALSO,'also')):
    for p,v in t.items():
        for w in v: back.setdefault(w,[]).append([p[0],p[1],k])
def size(w):
    u=w['users'] if isinstance(w['users'],list) else w['users'].split()
    return 'army' if 'army' in u else 'company' if 'company' in u else 'file' if 'file' in u and w['width']>=1.4 else 'one by one'
NOTE={'crown-road': 'with the bridge in; bridge out: only goblins get up, 244 s', 'east-road': 'with the bridge in; bridge out: goblins 66 s, a light scout alone 72 s', 'west-ramp': 'not in the ground that was walked; men, horses and trolls pass', 'east-ramp': 'not in the ground that was walked; men, horses and trolls pass', 'ditch-floor': 'walked on the land without the bridges, because it runs under the Pass bridge', 'mine-way': "open for men; horses when Terrain's eased beck banks are in (round 9)", 'terrace-edge': "open for men; horses and trolls when Terrain's ramp is in (round 9)", 'ridge-path': 'shut on round 8 by a crack; stone slabs across it come in round 9', 'notch': 'shut on round 8 by a step at (-114.4, -55.7), 1.8 m on the planned ground and 2.6 m in the finished rock', 'over-west': 'shut for men in mail on round 8 by steps in the finished rock; on the planned ground 764 s by day, 1053 s by night', 'over-east': 'shut on round 8 by steps in the finished rock; on the planned ground 1066 s by day, 1459 s by night', 'east-ledge': 'shut on round 8 by a column of castle rock at z -82 to -88; do not count on it'}
ways={}
for w in D['ways']:
    r=F[w['id']]; u=w['users'] if isinstance(w['users'],list) else w['users'].split()
    ways[w['id']]=dict(name=w['name'],size=size(w),width=w['width'],mounts=[m for m in ('horse','cart','troll','engine') if m in u],links=back.get(w['id'],[]),seconds=dict(day=r['man'],night=r['night'],storm=r['storm'],scout=r['scout']),**({'note':NOTE[w['id']]} if w['id'] in NOTE else {}))
out=dict(note='Which way of ways.json stands for which link (from, to) of Site.paths. main: the same line. also: another way between the same two places, unknown to the battle today. links []: the battle has no link for it. size: army, company in ranks, file (one behind the other), one by one. seconds: -1 is shut on the ground walked, see note.',places={str(k):v for k,v in Z.items()},links=[dict(link=[a,b],gate=g,main=MAIN.get((a,b),[]),also=ALSO.get((a,b),[])) for a,b,g in P],ways=ways)
json.dump(out,open(form+'/ways-links.json','w'),indent=1)
import collections
g=collections.defaultdict(list)
for k,v in ways.items(): g[v['size']].append(k)
for k,v in g.items(): print(k,len(v),', '.join(v))
print('no link',', '.join(k for k,v in ways.items() if not v['links']))
print('open links',[(p[0],p[1]) for p in P if p[:2] not in MAIN])
