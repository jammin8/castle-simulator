import json,sys
name=sys.argv[1]; d=json.load(open('Build/Form/walk/%s.json'%name)); W={w['id']:w for w in json.load(open('Build/Form/ways.json'))['ways']}
body={'one':'man','file':'man','company':'man','army':'man','horse':'horse','cart':'cart','engine':'engine','troll':'troll','climber':'climber','scout':'scout'}
def v(w,k): return '%5.0f'%w[k] if w.get(k,-1)>=0 else '    -'
print('%-20s  len   man  back night horse  cart  haul  engi troll climb scout  narrow          shut to its users'%'way')
for w in d['ways']:
    u=W.get(w['id'],{}).get('users') or []; shut=[x for x in u if w.get(body.get(x,x),-1)<0]; stuck={k[:-6]:v_ for k,v_ in w.items() if k.endswith('stuck')}
    print('%-20s %4.0f %s %s %s %s %s %s %s %s %s %s  %4.1f %-13s %s %s'%(w['id'],w.get('length',0),v(w,'man'),v(w,'man_back'),v(w,'night'),v(w,'horse'),v(w,'cart'),v(w,'hauled'),v(w,'engine'),v(w,'troll'),v(w,'climber'),v(w,'scout'),w.get('narrow',-1),w.get('narrow_at',''),','.join(shut) or 'ok',stuck if shut else ''))
print('not walked:',[k for k in W if k not in {w['id'] for w in d['ways']}])
