import json, os
import numpy as np
import kit

BURNS = {"timber": 0.8, "bark": 0.8, "cloth": 1.0, "straw": 1.0, "wicker": 0.9, "rope": 0.7, "thatch": 1.0, "leather": 0.4, "wax": 0.9, "paper": 1.0}


def write(y, folder):
    os.makedirs(folder, exist_ok=True)
    kinds, order, things = {}, {}, []
    for q in y.puts:
        if q is None:
            continue
        name = q.form.name
        f = kit.SHAPES[name]
        if name not in order:
            order[name] = len(order)
            area = np.bincount(q.form.stuff, minlength=len(kit.STUFF)).astype(float)
            burn = sum(area[kit.STUFF.index(k)] * v for k, v in BURNS.items()) / area.sum()
            high = round(float(q.form.high), 2)
            cover = f.get("cover", 0.0 if high < 0.35 or f.get("cloth") else min(1.0, high * 0.6))
            weight = f.get("weight", 20)
            kinds[name] = dict(id=order[name], shapes=len(f["use"]), high=high, cover=round(float(min(cover, high)), 2), blocks=bool(high > 0.35), crawl=bool(f.get("cloth") or f.get("against")), carry=1 if weight <= 30 else 2 if weight <= 70 else 4 if weight <= 180 else 0, roll=name in ("barrel", "wheel", "cart", "wagon", "barrow", "cask"), burns=round(float(burn), 2), hot=bool(f.get("hot")), kg=weight, breaks=f.get("breaks", "splinters"), who=f.get("who", "anyone"))
        things.append([order[name], q.form.variant, round(float(q.o[0]), 2), round(float(q.o[1]), 2), round(float(q.o[2]), 2), round(float(yaw(q)), 2), q.group if q.group is not None else -1])
    out = dict(axes="x east, y up, z south, metres; turn in radians about y, 0 looks south", kinds=kinds, groups=[[g["name"], g["reason"], g.get("who", "")] for g in y.groups], fields=["kind", "shape", "x", "y", "z", "turn", "group"], things=things)
    json.dump(out, open(os.path.join(folder, "things.json"), "w"), separators=(",", ":"))


def yaw(q):
    return np.arctan2(q.M[0, 2], q.M[2, 2])
