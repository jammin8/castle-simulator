import json, os, sys
import numpy as np
from scipy import ndimage as nd
from scipy.spatial import cKDTree
H, W, S, X0, Z0 = 1153, 1025, 0.5, -256.0, -312.0
Z, X = np.mgrid[0:H, 0:W] * S; X += X0; Z += Z0
LOOSE = ("brush", "path", "tracks", "wood", "forest", "scree", "coppice", "orchard", "tree line", "thicket", "wind-bent", "dead trees", "fallen trees", "hanging valley", "cirque", "avalanche", "combe", "tunnel", "ravine", "valley", "cone")
DITCH = (-46, 56, -118.5, -110)
OLD = ((-20, 87, 14), (11.5, 81, 8), (-33, 104, 6))
EDGE = 28.0
FAR = True
FOOT = 2.5
STEEP = 1.0
LINES = dict(crags="crag-path", ridge="ridge-path", scree="scree-path")

def ease(a, b, v): t = np.clip((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def dense(points, gap=0.2):
    p = np.asarray([q[:3] for q in points], float); s = np.r_[0, np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))]; t = np.linspace(0, s[-1], max(2, int(s[-1] / gap) + 1)); return np.stack([np.interp(t, s, p[:, k]) for k in range(p.shape[1])], 1)

def off(points, reach=6.0):
    p = np.asarray(points, float); d = np.full((H, W), 99.0); y = np.zeros((H, W)); a = p[(p[:, 0] > X0) & (p[:, 0] < -X0) & (p[:, 1] > Z0) & (p[:, 1] < 264)]
    if not len(a): return d, y
    lo, hi = a[:, :2].min(0) - reach, a[:, :2].max(0) + reach; box = np.s_[max(int((lo[1] - Z0) / S), 0):int((hi[1] - Z0) / S) + 2, max(int((lo[0] - X0) / S), 0):int((hi[0] - X0) / S) + 2]; q, i = cKDTree(a[:, :2]).query(np.c_[X[box].ravel(), Z[box].ravel()]); d[box] = q.reshape(X[box].shape)
    if a.shape[1] > 2: y[box] = a[i, 2].reshape(X[box].shape)
    return d, y

def front(): return ease(-92, -74, X) * ease(96, 78, X) * ease(40, 60, Z) * ease(212, 196, Z)

def ditch(): a, b, c, d = DITCH; return np.hypot(np.maximum(np.maximum(a - X, X - b), 0), np.maximum(np.maximum(c - Z, Z - d), 0))

def rim(): return np.minimum(np.minimum(X - X0, -X0 - X), np.minimum(Z - Z0, 264 - Z))

def at(h, x, z): return nd.map_coordinates(h, [(np.asarray(z) - Z0) / S, (np.asarray(x) - X0) / S], order=1, mode="nearest")

def tracks(old, ways):
    out = dict(old)
    for t, w in LINES.items(): q = dense(ways[w]["points"], 0.25)[:, :2]; k = max(1, round(1.0 / 0.25)); out[t] = [[round(float(a), 2), round(float(b), 2)] for a, b in np.vstack([q[:-1:k], q[-1:]])]
    return out

def grade(h, ways, spots=(("ridge-path", 0.0, 12.0, -118.0, -108.0),)):
    first = h
    for name, z0, z1, x0, x1 in spots:
        p = dense(ways[name]["points"], 0.1); d, y = off(p, 4); end = ease(z0, z0 + 1.5, Z) * ease(z1, z1 - 1.5, Z) * ease(x0, x0 + 1, X) * ease(x1, x1 - 1, X); e = np.maximum(d - 0.8, 0); h = h + (np.clip(h, y - 1.4 * e, y + 1.3 * e) - h) * end * (d < 4)
    line = 5.61 + np.maximum(0, 32.3 - Z) * 0.172; h = h - np.clip(h - line, 0, 0.6) * ease(2.5, 5, X) * ease(14.5, 12, X) * ease(25, 27, Z) * ease(34, 33, Z)
    print(f"graded: cut {np.maximum(first - h, 0).sum() / 4:.0f} m3, most {(first - h).max():.2f} m; filled most {(h - first).max():.2f} m"); return h

def floor(h, sink=(-23.4, 66.4, -0.86), fall=0.008):
    d = np.hypot(X - sink[0], Z - sink[1]); low = nd.label(h < 0.5)[0]; m = (low == low[int((53.5 - Z0) / S), int((-18.5 - X0) / S)]) & (Z < 66.4) & (Z > 34) & (np.abs(X + 21) < 15); u = np.where(m, np.maximum(h, sink[2] + fall * d), h); print(f"lane floor: {(u > h).sum() / 4:.0f} m2 raised by at most {(u - h).max():.2f} m"); return u

def calm(h, keep, power, size=float(os.environ.get("SIZE", "16")), turns=400):
    D = np.where(keep >= 1, 1e4, 1 / np.maximum(power, 1e-3) + 60 * keep ** 2 / np.maximum(1 - keep, 1e-3)); D = np.minimum(D, 1e4); lam = size / S ** 4
    lap = lambda u: (lambda v: v[2:, 1:-1] + v[:-2, 1:-1] + v[1:-1, 2:] + v[1:-1, :-2] - 4 * u)(np.pad(u, 1, mode="edge")); A = lambda u: D * u + lam * lap(lap(u)); base = nd.gaussian_filter(h, 2); r = D * (h - base) - lam * lap(lap(base)); u = np.zeros_like(h); M = 1 / (D + 20 * lam); z = r * M; p = z.copy(); rz = (r * z).sum(); stop = rz * 1e-7
    for n in range(turns):
        q = A(p); a = rz / (p * q).sum(); u += a * p; r -= a * q; z = r * M; new = (r * z).sum()
        if new < stop: break
        p = z + new / rz * p; rz = new
    print(f"calm: {n + 1} turns"); return base + u

def grain(path): return np.fromfile(path, "<f4").reshape(H, W).astype(float)

def brew(source, path):
    h = np.fromfile(source, "<f4").reshape(2000, 2000).astype(float); h = np.pad(h[480:1180, 380:760], ((0, H - 700), (0, W - 380)), mode="symmetric"); r = h - nd.gaussian_filter(h, 2.6); e = np.sqrt(nd.gaussian_filter(r * r, 14)); r = np.clip(r / np.maximum(e, 0.03), -2.4, 2.4); r /= r.std(); (r - nd.gaussian_filter(r, 4)).astype("<f4").tofile(path)

def hold(base, ways, crag, reach):
    now = f"{base}/now"; u8 = lambda n: np.fromfile(f"{now}/{n}", "u1").reshape(H, W); kind, hard, deep, made = u8("inner-kind.u8"), u8("inner-hard.u8") / 255, u8("inner-depth.u8") / 20, u8("made.u8") > 0
    ring = np.loadtxt(f"{now}/ring.txt"); far = np.full((H, W), 1e9); inside = np.zeros((H, W), bool)
    for (ax, az), (bx, bz) in zip(ring, np.roll(ring, -1, 0)): t = np.clip(((X - ax) * (bx - ax) + (Z - az) * (bz - az)) / max(1e-9, (bx - ax) ** 2 + (bz - az) ** 2), 0, 1); far = np.minimum(far, np.hypot(X - ax - t * (bx - ax), Z - az - t * (bz - az))); inside ^= ((az > Z) != (bz > Z)) & (X < (bx - ax) * (Z - az) / ((bz - az) or 1e-9) + ax)
    stiff = np.isin(kind, [0, 1, 2, 3, 4, 12, 13, 14, 15, 16, 17]) | ((kind >= 18) & (kind < 255)) | made; far_from = nd.distance_transform_edt(~stiff) * S; k = 1 - ease(0.4, 2.0, far_from); k = np.maximum(k, (1 - ease(0.15, 0.6, deep) * ease(0.75, 0.4, hard)) * STEEP); k = np.maximum(k, np.where(inside, 1, 1 - ease(FOOT, 2 * FOOT, far))); k = np.maximum(k, 1 - ease(reach, reach + 2.5, crag))
    water = json.load(open(f"{base}/water.json")); lines = [([(q["x"], q["z"]) for q in s["points"]], 0.5 + max(max(q["left"], q["right"]) for q in s["points"][::4])) for s in water["streams"].values()] + [(s["outline"] + s["outline"][:1], 1.0) for s in water["still"]] + [([(q["x"], q["z"]) for q in json.load(open(f"{now}/brook.json"))["points"]], 1.2)]
    for q, half in lines: d = off(dense([(*a, 0) for a in q], 0.3)[:, :2], half + 6)[0]; k = np.maximum(k, 1 - ease(half + 0.8, half + 3.5, d))
    for g in json.load(open(f"{base}/plan.json"))["gates"].values() if isinstance(json.load(open(f"{base}/plan.json")).get("gates"), dict) else []: k = np.maximum(k, 1 - ease(g["width"] / 2 + 4, g["width"] / 2 + 7, np.hypot(X - g["at"][0], Z - g["at"][1])))
    walk = np.full((H, W), 99.0)
    for w in ways.values():
        if len(w["points"]) > 1: walk = np.minimum(walk, off(dense(w["points"], 0.25)[:, :2], w["width"] / 2 + 5)[0] - min(w["width"], 2.4) / 2)
    for w in ways.values():
        if w["kind"] in ("secret", "hidden") and len(w["points"]) > 1: k = np.maximum(k, 1 - ease(w["width"] / 2 + 2, w["width"] / 2 + 5, off(dense(w["points"], 0.25)[:, :2], w["width"] / 2 + 6)[0]))
    listed = json.load(open(f"{base}/places.json")); listed = listed if isinstance(listed, list) else listed.get("places") or next(v for v in listed.values() if isinstance(v, list))
    for q in listed:
        if q.get("at") and not any(t in q["kind"] for t in LOOSE): r = min(q.get("radius", 4), 16); k = np.maximum(k, 1 - ease(r + 1, r + 4, np.hypot(X - q["at"][0], Z - q["at"][-1])))
    for x, z, r in OLD: k = np.maximum(k, 1 - ease(r + 1, r + 4, np.hypot(X - x, Z - z)))
    if FAR: k = np.maximum(k, ease(100, 122, far) * (1 - front()))
    k = np.maximum(k, 1 - ease(0.5, 4, ditch()))
    k = np.maximum(k, 1 - ease(EDGE + 0.5, EDGE + 8, rim()))
    dam = off(dense([(*q[:2], 0) for q in ways["moraine"]["points"]], 0.5)[:, :2], 26)[0]; k = np.maximum(k, 1 - ease(15, 22, dam))
    return np.clip(k, 0, 1), walk, far

def after(base, crag, texture, reach=5.0, most=float(os.environ.get("MOST", "1.4")), target=(0.045, 0.062)):
    now = f"{base}/now"; rd = lambda n: np.fromfile(f"{now}/{n}", "<f4").reshape(H, W).astype(float); ways = {w["id"]: w for w in json.load(open(f"{base}/ways.json"))["ways"]}; lines = tracks(json.load(open(f"{now}/tracks.json")), ways); h0 = rd("inner.f32"); h = floor(grade(h0, ways)); k, walk, far = hold(base, ways, np.fromfile(crag, "<f4").reshape(H, W).astype(float), reach); fixed = np.abs(h - h0) > 0.01
    slope = np.degrees(np.arctan(np.hypot(*np.gradient(nd.gaussian_filter(h, 5), S)))); power = 0.05 + 0.95 * ease(7, 15, slope) * (1 - 0.5 * front() * ease(95, 115, far)); on = 1 - ease(0.0, 1.0, walk); near = np.maximum(k, 0.55 * on); u = calm(h, near, power); d = u - h; d = most * np.tanh(d / most) * (1 - ease(0.97, 1, k)); out = h + d; stone = np.fromfile(crag, "<f4").reshape(H, W) < reach; stone |= (rim() <= EDGE) | (ditch() <= 0); out = np.where(stone | (k >= 1) & ~fixed, h0, out); free = (1 - k) * (1 - 0.75 * on)
    r = grain(texture); amp = (1 + 0.35 * front()) * (target[0] + (target[1] - target[0]) * ease(8, 28, slope)); worn = np.clip(1 + 0.45 * (lambda q: q / q.std())(nd.gaussian_filter(np.random.default_rng(1401).normal(size=(H, W)), 12)), 0.45, 1.7); lack = nd.gaussian_filter((out - nd.gaussian_filter(out, 4)) ** 2, 6) ** 0.5; give = np.sqrt(np.maximum((amp * worn) ** 2 - lack ** 2, 0)); out = out + r * give * free * ~stone; change = out - h0
    print(f"ground: {(np.abs(change) > 0.02).sum() / 4:.0f} m2 changed, cut {np.maximum(-change, 0).sum() / 4:.0f} m3, filled {np.maximum(change, 0).sum() / 4:.0f} m3, most {-change.min():.2f} down {change.max():.2f} up"); return out, lines, k, change

if __name__ == "__main__":
    base, crag, texture, to = sys.argv[1:5]; out, lines, k, change = after(base, crag, texture, float(os.environ.get("REACH", "5"))); os.makedirs(to, exist_ok=True); out.astype("<f4").tofile(f"{to}/inner.f32"); k.astype("<f4").tofile(f"{to}/keep.f32"); json.dump(lines, open(f"{to}/tracks.json", "w"))
    for n in ("inner-bare.f32", "shaped.f32"): (np.fromfile(f"{base}/now/{n}", "<f4").reshape(H, W) + change).astype("<f4").tofile(f"{to}/{n}")
