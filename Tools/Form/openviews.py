import json, os, sys
import numpy as np
HERE = os.path.dirname(os.path.abspath(__file__)); FORM = os.path.join(HERE, "../../Build/Form")
VIEWS = [("Lantern Force", "tower", "Great tower"), ("Lower Mouth", "tower", "Ravine tower"), ("Rust Hole", "tower", "Shoulder turret"), ("Cold Breath", "spot", "the field", (0, 60, 2)), ("Beck Arch", "tower", "Sheep tower"),
 ("The Quarrel", "gate", "Crown gate"), ("The Long Eave", "tower", "Mill tower"), ("Fowler's Hide", "tower", "Eagle tower"), ("The Meeting Ash", "gate", "Crown gate"), ("Saddle Cairn", "spot", "the Pass road", (-6, -160, 1))]
STOP = {"Lower Mouth", "Cold Breath"}

def mesh(folder):
    b = open(folder + "/world.vmsh", "rb").read(); assert b[:4] == b"VMSH"; n, m = np.frombuffer(b, "<u4", 2, 4); o = 12
    p = np.frombuffer(b, "<f8", n * 3, o).reshape(-1, 3); o += n * 24; f = np.frombuffer(b, "<i4", m * 3, o).reshape(-1, 3); o += m * 12
    k = np.frombuffer(b, "u1", m, o); o += m; t = np.frombuffer(b, "<i4", m, o); names = {}
    for line in open(folder + "/world.names"):
        q = line.split()
        if q and q[0] == "tag": names[int(q[1])] = " ".join(q[2:])
    keep = k != 255
    return p, f[keep], t[keep], names

def near(p, f, a, b, reach=4.0):
    d = b[[0, 2]] - a[[0, 2]]; l = np.hypot(*d); d = d / l; q = p[:, [0, 2]] - a[[0, 2]]; s = q @ d; c = q @ np.array([-d[1], d[0]])
    s, c = s[f], c[f]; return (s.max(1) > -reach) & (s.min(1) < l + reach) & (c.max(1) > -reach) & (c.min(1) < reach)

def first(v0, e1, e2, o, g):
    d = g - o; h = np.cross(d, e2); a = np.einsum("ij,ij->i", e1, h); ok = np.abs(a) > 1e-12; i = np.where(ok, 1 / np.where(ok, a, 1), 0); s = o - v0; u = i * np.einsum("ij,ij->i", s, h); q = np.cross(s, e1); v = i * (q @ d); t = i * np.einsum("ij,ij->i", e2, q)
    hit = ok & (u >= 0) & (v >= 0) & (u + v <= 1) & (t > 0) & (t < 1)
    if not hit.any(): return None
    k = np.where(hit)[0][np.argmin(t[hit])]; return k, t[k]

def run(folder, only=()):
    plan = json.load(open(folder + "/plan.json" if os.path.exists(folder + "/plan.json") else FORM + "/plan.json")); places = json.load(open(FORM + "/places.json")); places = places if isinstance(places, list) else places["places"]
    p, every, tags, names = mesh(folder); at = {q["name"]: q for q in places}; towers = {t["name"]: t for t in plan["towers"].values()}; towers["Great tower"] = plan["great_tower"]; gates = {g["name"]: g for g in plan["gates"].values()}; bad = 0
    for view in VIEWS:
        if only and view[0] not in only: continue
        q = at[view[0]]; rest = q.get("rest") or [q["at"][0], q["level"], q["at"][1]]; eye = np.array([rest[0], 0, rest[2]], float); own = ("keep/tower",) if view[2] == "Great tower" else ()
        if q.get("view") and q["view"] != view[2]: print("%s: places.json wants the view to %s, this test looks at %s" % (view[0], q["view"], view[2]))
        if view[1] == "tower": t = towers[view[2]]; goal = [np.array([t["at"][0], t["top"] - h, t["at"][1]], float) for h in (-0.5, 1.5, 4)]; skin = t["radius"] + 1.5 if "radius" in t else 9
        elif view[1] == "gate": g = gates[view[2]]; goal = [np.array([g["at"][0], g["sill"] + h, g["at"][1] + 1.0], float) for h in (1.5, 3, 6)]; skin = 4
        else: x, z, _ = view[3]; goal = [np.array([x + a, 0, z], float) for a in (-15, 0, 15)]; skin = 0.8
        far = near(p, every, eye, goal[1], 24.0); f, tag = every[far], tags[far]
        ground = lambda x, z, top: max((float(y) for y in floor(p, f, x, z) if y <= top), default=None)
        if view[1] == "spot":
            for g in goal: g[1] = ground(g[0], g[2], 1e9) + 1.7
        total, open_, shut = 0, 0, {}
        face = goal[1] - eye; face[1] = 0; face /= np.hypot(face[0], face[2]); side = np.array([-face[2], 0, face[0]])
        for ahead in (0.5, 2.0, 4.0):
            for off in (-1.0, 0.0, 1.0):
                e = eye + face * ahead + side * off; y = ground(e[0], e[2], rest[1] + 2.5)
                if y is None: continue
                e[1] = y + 1.55
                for g in goal:
                    pick = near(p, f, e, g); fk = f[pick]; tk = tag[pick]; a = p[fk[:, 0]]; r = first(a, p[fk[:, 1]] - a, p[fk[:, 2]] - a, e, g); total += 1; l = np.linalg.norm(g - e)
                    if r is None or (1 - r[1]) * l < skin or names.get(int(tk[r[0]]), "?").startswith(own or ("\0",)): open_ += 1
                    else: w = e + (g - e) * r[1]; key = names.get(int(tk[r[0]]), "?"); shut.setdefault(key, [0, w]); shut[key][0] += 1
        state = "open" if open_ >= 3 else "CLOSED"; bad += state == "CLOSED" and view[0] in STOP
        print("%-16s to %-16s %-6s %2d of %2d lines clear%s" % (view[0], view[2], state, open_, total, "".join("; %s closes %d near (%.0f, %.1f, %.0f)" % (n, c, *w) for n, (c, w) in sorted(shut.items(), key=lambda s: -s[1][0])[:3])))
    print("STOPS THE ROUND" if bad else "views do not stop the round")

def floor(p, f, x, z):
    a, b, c = p[f[:, 0]][:, [0, 2]], p[f[:, 1]][:, [0, 2]], p[f[:, 2]][:, [0, 2]]
    box = (np.minimum(np.minimum(a[:, 0], b[:, 0]), c[:, 0]) <= x) & (np.maximum(np.maximum(a[:, 0], b[:, 0]), c[:, 0]) >= x) & (np.minimum(np.minimum(a[:, 1], b[:, 1]), c[:, 1]) <= z) & (np.maximum(np.maximum(a[:, 1], b[:, 1]), c[:, 1]) >= z)
    for t in f[box]:
        A, B, C = p[t]; d = (B[2] - C[2]) * (A[0] - C[0]) + (C[0] - B[0]) * (A[2] - C[2])
        if abs(d) < 1e-12: continue
        u = ((B[2] - C[2]) * (x - C[0]) + (C[0] - B[0]) * (z - C[2])) / d; v = ((C[2] - A[2]) * (x - C[0]) + (A[0] - C[0]) * (z - C[2])) / d
        if u >= 0 and v >= 0 and u + v <= 1: yield u * A[1] + v * B[1] + (1 - u - v) * C[1]

if __name__ == "__main__": run(sys.argv[1], sys.argv[2:])
