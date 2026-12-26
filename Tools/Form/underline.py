import json,math
w=json.load(open('Build/Form/wild-ways.json'))['ways']
p=[tuple(q) for q in w['Secret_way']['points']+w['Secret_way_below']['points']]
cuts=[('mouth',-142.3,-140.61,'slab',0),('rift',-140.61,-126.99,'broken',0),('rift',-126.99,-115.12,'broken',0),('drop',-115.12,-113.71,'cliff',0),('rift',-113.71,-107.37,'broken',0),('rift',-107.37,-99.01,'slab',0),('chamber',-99.01,-92.27,'gravel',0),('passage',-92.27,-79.87,'stairs',0),('passage',-79.87,-67.14,'stairs',0),('beck',-67.14,-55.81,'shallow',0.45),('steps',-55.81,-41.46,'stairs',0),('head',-41.46,-17.86,'slab',0)]
out=[];tot=0;at=0
for n,a,b,g,d in cuts:
    i=at; j=min(range(i+1,len(p)),key=lambda k:abs(p[k][0]-b)); at=j; s=p[i:j+1]
    l=sum(math.dist((u[0],u[2]),(v[0],v[2])) for u,v in zip(s,s[1:])); r=s[-1][1]-s[0][1]; tot+=l
    wd=sum(q[3] for q in s)/len(s) if n in('chamber','drop') else min(q[3] for q in s); h=min(q[4] for q in s) if n=='mouth' else sum(q[4] for q in s)/len(s)
    out.append('        Stretch(name: "%s", length: %.1f, rise: %.1f, width: %.2f, height: %.2f, depth: %s, ground: .%s),'%(n,l,r,wd,h,d,g))
out.append('        Stretch(name: "ladder", length: 0.4, rise: 2.7, width: 0.8, height: 2.7, depth: 0, ground: .cliff),')
s=open('Sources/Under.swift').read(); a=s.index('        Stretch(name: "mouth"'); b=s.index('    ]\n',a)
s=s[:a]+'\n'.join(out)+'\n'+s[b:]
open('Sources/Under.swift','w').write(s); print('\n'.join(out),round(tot,1))
