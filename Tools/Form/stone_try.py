import sys, os
sys.path.insert(0, "Tools/Form")
from world import *
w = World.__new__(World); w.items=[];w.places=[];w.copies=[];w.ways=[];w.part="gates"; w.ground=None
wall=box((0,0),12,3,0,7); 
w.add(wall, dict(side="wall_face", top="paving"), "gate/9/wall")
for x in (-5.2,-3.1,-1,1.1,3.2,5.2): w.add(box((x,1.225),1.3 if abs(x)<5 else 1.6,0.55,7,8.7), dict(side="wall_face", top="wall_top"), "gate/9/top")
w.add(box((0,1.225),12,0.55,7,7.95), dict(side="wall_face", top="wall_top"), "gate/9/top")
w.cut(arch((0,0),(0,1),4,4.2,5,0,sides=24), "opening", "gate/9/arch")
w.cut(box((-4,1.2),0.12,1.4,2.5,3.6), "opening","gate/9/slit")
w.cut(box((4.2,1.2),0.9,1.4,0.5,2.5), "opening","gate/9/slit")
w.add(round_((9,0),2.5,0,8,2.2,sides=40), dict(side="wall_face", top="paving"), "gate/9/drum")
built, owner, tags, gid = join(w, None); p,t,k,g = arrays(built, owner, gid)
os.makedirs("Build/Form/try",exist_ok=True)
save("Build/Form/try/stonetest", p,t,k,g,tags,w); print(len(p),len(t))
