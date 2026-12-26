import os, sys
sys.path[:0] = [os.path.dirname(os.path.abspath(__file__)), os.path.join(os.path.dirname(os.path.abspath(__file__)), "parts")]
import world as W
x0, x1, z0, z1 = map(float, sys.argv[1].split(","))
keep, old = tuple(sys.argv[2].split(",")), W.build


def build(parts, world, *a, **k):
    out = old(parts, world, *a, **k)
    near = lambda i: (lambda b: b[0] < x1 and b[3] > x0 and b[2] < z1 and b[5] > z0)(i["solid"].bounding_box())
    world.items[:] = [i for i in world.items if str(i.get("piece", "")).startswith(keep) and near(i)]
    world.copies[:] = [c for c in world.copies if x0 < c["frames"][0][0] < x1 and z0 < c["frames"][0][2] < z1]
    return out


W.build = build
sys.argv = ["world.py"] + sys.argv[3:]
W.main()
