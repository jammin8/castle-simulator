import sys, numpy as np
sys.path.insert(0,'tool'); import world, plan
g=world.Ground(sys.argv[1])
def cam(name,wall,leg,s,outs=(5,6,7,8,9),alongs=(-6,-4,4,6)):
    l=world.Leg(wall,leg); best=None
    f=l.at(s,l.thick/2+0.3); fy=g(*f)
    for o in outs:
        for a in alongs:
            e=l.at(s+a,l.thick/2+o); ey=g(*e)+1.7; t=np.linspace(0.05,0.95,30); lx=e[0]+(f[0]-e[0])*t; lz=e[1]+(f[1]-e[1])*t; ly=ey+(fy+0.4-ey)*t; clear=(ly-g(lx,lz)).min(); down=(ey-fy)/np.hypot(*(e-f))
            score=min(clear,0.6)-abs(down-0.12)*1.5
            if best is None or score>best[0]: best=(score,e,ey,clear,down)
    sc,e,ey,cl,d=best; print(f"{name} stand {e[0]:.1f} - {e[1]:.1f} {f[0]:.1f} {fy+0.9:.1f} {f[1]:.1f} 48   # score {sc:.2f} clear {cl:.2f} down {d:.2f} eye {ey:.1f} foot {fy:.1f}")
for a in sys.argv[2:]: n,w,l,s=a.split(','); cam(n,int(w),int(l),float(s))
