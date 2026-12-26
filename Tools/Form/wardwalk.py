import json, math, os
import numpy as np
from scipy import ndimage, sparse
from scipy.sparse.csgraph import dijkstra
import plan
from world import legs

S, X0, Z0, X1, Z1 = 0.25, -60.0, -106.0, 62.0, 6.0
W, H = int((X1 - X0) / S), int((Z1 - Z0) / S)
SKIP = ("ground", "paving", "drains", "none", "drain", "terrace steps")
ANIMALS = ("kennels dog door", "pigsty pig door", "poultry house pop")


def raster(solids, Y, low=0.42, high=1.8):
    block = np.zeros((H, W), bool)
    r = np.random.default_rng(1)
    for s in solids:
        q = np.array(s.bounding_box())
        if q[3] < X0 or q[0] > X1 or q[5] < Z0 or q[2] > Z1:
            continue
        m = s.to_mesh()
        p, t = np.asarray(m.vert_properties[:, :3], float), np.asarray(m.tri_verts)
        a, b, c = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]
        area = np.linalg.norm(np.cross(b - a, c - a), axis=1) / 2
        n = np.clip((area / 0.012).astype(int) + 1, 1, 20000)
        i = np.repeat(np.arange(len(a)), n)
        for part in np.array_split(i, max(1, len(i) // 1000000)):
            u, v = r.random(len(part)), r.random(len(part))
            o = u + v > 1
            u[o], v[o] = 1 - u[o], 1 - v[o]
            e = a[part] + (b[part] - a[part]) * u[:, None] + (c[part] - a[part]) * v[:, None]
            x, z = ((e[:, 0] - X0) / S).astype(int), ((e[:, 2] - Z0) / S).astype(int)
            k = (x >= 0) & (x < W) & (z >= 0) & (z < H)
            x, z, h = x[k], z[k], e[k, 1]
            k = (h > Y[z, x] + low) & (h < Y[z, x] + high)
            block[z[k], x[k]] = True
    return block


def between(X, Z, a, b):
    d = np.array([b[0] - a[0], b[1] - a[1]], float)
    k = np.clip(((X - a[0]) * d[0] + (Z - a[1]) * d[1]) / max(d @ d, 1e-9), 0, 1)
    return np.hypot(X - a[0] - k * d[0], Z - a[1] - k * d[1])


def run(w, others=(), lanes=None):
    gx, gz = X0 + (np.arange(W) + 0.5) * S, Z0 + (np.arange(H) + 0.5) * S
    X, Z = np.meshgrid(gx, gz)
    Y = np.asarray(w.ground(X.ravel(), Z.ravel())).reshape(H, W)
    mine = []
    for q in w.items:
        if q["op"] == "add" and q["owners"]:
            names = {str(v[1]).split("/")[-1].split(".")[0] for v in q["owners"].values()}
            if not all(n.startswith(SKIP) for n in names):
                mine.append(q["solid"])
    block = raster(mine + list(others), Y)
    for wall in plan.WALLS:
        for leg in legs(wall):
            block |= between(X, Z, leg.a, leg.b) < leg.thick / 2
    for t in (plan.TOWERS.values() if isinstance(plan.TOWERS, dict) else plan.TOWERS):
        block |= np.hypot(X - t["at"][0], Z - t["at"][1]) < t["radius"]
    for number, g in plan.GATES.items():
        out = np.array(legs(g["wall"])[g["leg"]].out, float)
        at = np.array(g["at"], float)
        side, deep = (X - at[0]) * out[1] - (Z - at[1]) * out[0], (X - at[0]) * out[0] + (Z - at[1]) * out[1]
        block &= ~((np.abs(side) < g["width"] / 2) & (np.abs(deep) < 3.5))
    free = ndimage.distance_transform_edt(~block) * S
    walk = free > 0.4
    road = np.full((H, W), 1e9)
    for _, pts, half, _ in lanes:
        for a, b in zip(pts, pts[1:]):
            road = np.minimum(road, between(X, Z, a, b) - half)
    start = (road < 0) & walk
    idx = np.arange(H * W).reshape(H, W)
    rows, cols, val = [], [], []
    for dz, dx in ((0, 1), (1, 0), (1, 1), (1, -1)):
        a, b = np.s_[:H - dz, max(0, -dx):W - max(0, dx)], np.s_[dz:, max(0, dx):W - max(0, -dx)]
        k = walk[a] & walk[b] & (np.abs(Y[a] - Y[b]) < 0.32)
        v = np.full(k.sum(), S * math.hypot(dx, dz))
        rows += [idx[a][k], idx[b][k]]
        cols += [idx[b][k], idx[a][k]]
        val += [v, v]
    m = sparse.csr_matrix((np.concatenate(val), (np.concatenate(rows), np.concatenate(cols))), shape=(H * W, H * W))
    far = dijkstra(m, indices=idx[start], min_only=True).reshape(H, W)
    bad, seen, high = 0, 0, 0
    ways = [np.array(q[2] if len(q) > 2 else q[-1], float) for q in w.ways]
    ends = np.array([p[:3] for q in ways for p in (q[0], q[-1])]) if ways else np.zeros((0, 3))
    climbs = np.array([[float(v) for v in q[2:5]] for q in w.places if q[0] in ("stair", "ladder")] or np.zeros((0, 3)))
    for what, name, x, y, z, *rest in w.places:
        own = name.replace("_", " ")
        if what != "door" or rest[-1] != w.part or own.startswith(ANIMALS):
            continue
        fx, fz, wide, tall = map(float, rest[:4])
        x, y, z = float(x), float(y), float(z)
        if y - float(w.ground(x + fx * 0.9, z + fz * 0.9)) > 1.1:
            high += 1
            steps = np.vstack([ends, climbs])
            if not any(k in own for k in ("hoist", "loft door", "hatch", "pitch")) and not (np.hypot(steps[:, 0] - x, steps[:, 2] - z) < 3.6).any():
                bad += 1
                print(f"WALK {own}: {y - float(w.ground(x, z)):.1f} m above the ground and no stair or ladder within 3.6 m")
            continue
        seen += 1
        i, j = int((x + fx * 0.9 - X0) / S), int((z + fz * 0.9 - Z0) / S)
        a = np.s_[max(0, j - 2):j + 3, max(0, i - 2):i + 3]
        if not walk[a].any() or not np.isfinite(far[a]).any():
            bad += 1
            print(f"WALK {own}: {'no room before it' if not walk[a].any() else 'cut off from every road'} at {x + fx * 0.9:.1f} {z + fz * 0.9:.1f}, free {free[a].max():.2f} m")
        for o in (0.35, 0.7, 1.0):
            drop = y - float(w.ground(x + fx * o, z + fz * o))
            if not -0.45 < drop < 0.7:
                bad += 1
                print(f"FLOOR {own}: ground {drop:.2f} m under the sill, {o} m outside")
                break
    print(f"doors walked to: {seen}, upper doors with a stair: {high}, faults: {bad}")
    return bad, dict(free=free, far=far, road=road, Y=Y)
