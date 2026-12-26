import json, os, sys
import numpy as np
from scipy import ndimage as nd
from scipy.spatial import cKDTree
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_ways as W

X0, X1, Z0, Z1, S = -130.0, 130.0, -180.0, 80.0, .2
NX, NZ = int((X1 - X0) / S) + 1, int((Z1 - Z0) / S) + 1


def drop(A, h):
    c = A.mean(1); A = A[(c[:, 0] > X0) & (c[:, 0] < X1) & (c[:, 2] > Z0) & (c[:, 2] < Z1)]; e = np.linalg.norm(np.roll(A, -1, 1) - A, axis=2).max(1); k = np.minimum(np.ceil(e / (S * .7)).astype(int), 80)
    for q in np.unique(k):
        B = A[k == q]; u, v = np.meshgrid(np.arange(q + 1), np.arange(q + 1)); s = u + v <= q; u, v = u[s] / q, v[s] / q
        for part in np.array_split(B, max(1, len(B) * len(u) // 4000000)): p = (part[:, None, 0] * (1 - u - v)[None, :, None] + part[:, None, 1] * u[None, :, None] + part[:, None, 2] * v[None, :, None]).reshape(-1, 3); i, j = np.round((p[:, 0] - X0) / S).astype(int), np.round((p[:, 2] - Z0) / S).astype(int); ok = (i >= 0) & (j >= 0) & (i < NX) & (j < NZ); np.maximum.at(h, (i[ok], j[ok]), p[ok, 1])
    return h


def main():
    world, names, crenels, ground = sys.argv[1:5]; sets = [a.split("=") for a in sys.argv[5:]]; x, z = X0 + np.arange(NX) * S, Z0 + np.arange(NZ) * S; X, Z = np.meshgrid(x, z, indexing="ij"); G = nd.map_coordinates(np.load(ground)["G"].astype(float), [(Z + 312) * 4, (X + 256) * 4], order=1)
    b = np.memmap(world, "u1", "r"); n, t = (int(v) for v in np.frombuffer(b[4:12].tobytes(), "<u4")); P = np.frombuffer(b[12:12 + n * 24], "<f8").reshape(-1, 3); T = np.frombuffer(b[12 + n * 24:12 + n * 24 + t * 12], "<i4").reshape(-1, 3); tag = np.frombuffer(b[12 + n * 24 + t * 13:12 + n * 24 + t * 17], "<i4"); who = {int(l.split()[1]): l.split()[-1] for l in open(names) if l.startswith("tag ")}; own = np.array([who.get(k, "none") for k in range(tag.max() + 1)]); built = drop(P[T[np.isin(own[np.maximum(tag, 0)], ["curtain", "towers", "gates", "keep", "wards"])]], np.full((NX, NZ), -99.0)); print("built", int((built > -50).sum() * S * S), "m2")
    H = {}
    for name, d in sets:
        d, *more = d.split(","); h = G.copy()
        for s in ("west", "south", "north", "east"): p, f, _ = W.read(f"{d}/crag-{s}.vmsh"); h = drop(p[f], h)
        for e in more: p, f, _ = W.read(e); h = drop(p[f], h)
        H[name] = h
    eyes = []; walls = []
    for w, l in json.load(open(crenels))["walls"].items():
        for c in l:
            i, j = int(round((c["x"] - X0) / S)), int(round((c["z"] - Z0) / S))
            if not c["passable"]: continue
            a = built[i - 6:i + 7, j - 6:j + 7]; y = np.percentile(a[a > -50], 60) if (a > -50).any() else -99; eyes.append((c["x"], y + .5, c["z"], w)); walls.append((c["x"], c["z"]))
    E = np.array([e[:3] for e in eyes]); base = H[sets[0][0]]; near, _ = cKDTree(np.array(walls)).query(np.c_[X[::8, ::8].ravel(), Z[::8, ::8].ravel()]); pick = near.reshape(X[::8, ::8].shape); ok = (pick > 1.5) & (pick < 60) & (built[::8, ::8] < -50) & (np.hypot(X[::8, ::8] / 1.12, Z[::8, ::8] + 50) > 48); q = np.argwhere(ok) * 8; tx, tz = x[q[:, 0]], z[q[:, 1]]; print("firing places", len(E), "marks", len(q)); count = {}; clear = ~nd.binary_dilation(built > -50, iterations=1)
    for name, h in H.items():
        ty = h[q[:, 0], q[:, 1]] + 1.0; whole = np.maximum(h, built); seen = np.zeros(len(q), int)
        for e in E:
            d = np.hypot(tx - e[0], tz - e[2]); w = np.flatnonzero(d < 80); r = np.linspace(0, 1, 260)[None]; dx, dz = tx[w] - e[0], tz[w] - e[2]; at = r * d[w][:, None]; i = np.round((e[0] + dx[:, None] * r - X0) / S).astype(int); j = np.round((e[2] + dz[:, None] * r - Z0) / S).astype(int); line = e[1] + (ty[w] - e[1])[:, None] * r; low = np.arctan2(e[1] - ty[w], d[w]) < np.radians(60); seen[w] += ((whole[i, j] < line) | (at < 1.0) | (at > d[w][:, None] - .5)).all(1) & low
        count[name] = seen
    side = np.where(tz > -16, "south", np.where(tz < -88.9, "north", np.where(tx > 0, "east", "west"))); first = sets[0][0]
    for name in H:
        c = count[name]; print(name.ljust(10), " ".join(f"{s}: seen by none {(c[side == s] == 0).mean() * 100:.1f}% by one {(c[side == s] == 1).mean() * 100:.1f}% mean {c[side == s].mean():.1f}" for s in ("south", "west", "north", "east")))
    for name in list(H)[1:]:
        lost = (count[first] > 0) & (count[name] == 0); won = (count[first] == 0) & (count[name] > 0); print(name, "against", first, "newly hidden", int(lost.sum()), "newly seen", int(won.sum())); lab = [(round(float(a)), round(float(b))) for a, b in zip(tx[lost], tz[lost])]; print("   hidden at", lab[:40]); d = H[name] - base; box = lambda a, b, c, e: d[int((a - X0) / S):int((b - X0) / S), int((c - Z0) / S):int((e - Z0) / S)]; sw = box(-98, -83, -101, -81); print("   Swallow: height change from", round(float(sw.min()), 2), "to", round(float(sw.max()), 2), "cells over 5 cm", int((abs(sw) > .05).sum()))
    if os.environ.get("FOLD"):
        a0, a1, b0, b1 = map(float, os.environ["FOLD"].split(",")); i = np.argwhere((X > a0) & (X < a1) & (Z > b0) & (Z < b1) & np.all([np.abs(h - base) < .1 for h in H.values()], axis=0) & (np.hypot(*np.gradient(base, S)) < .35) & (base < G + 1.5))[::11]; F = np.array([(x[a], base[a, b] + 1.8, z[b]) for a, b in i]); r = np.linspace(0, 1, 300)
        tops = np.argwhere(built > np.quantile(built[built > 0], .9)); tops = tops[::max(1, len(tops) // 200)]; more = np.array([(x[a], built[a, b] + 1.7, z[b]) for a, b in tops]); eye = np.concatenate([E, more[np.hypot(more[:, 0] - 75, more[:, 2] + 73) < 90]])
        for name, h in H.items():
            whole = np.maximum(h, built); hid = 0
            for t in F: L = eye[:, None] + (t - eye)[:, None] * r[None, :, None]; u = np.round((L[..., 0] - X0) / S).astype(int); w = np.round((L[..., 2] - Z0) / S).astype(int); q_ = np.linalg.norm(t - eye, axis=1)[:, None]; hid += not ((whole[u, w] < L[..., 1]) | (r * q_ < 1.0) | (r * q_ > q_ - .4)).all(1).any()
            print("fold", name, "floor points", len(F), "eyes", len(eye), "unseen", hid)
    rows = []
    for u in np.arange(-46, 57, 3.0):
        r = []
        for name, h in H.items():
            i = int(round((u - X0) / S)); a, b = int((-119 - Z0) / S), int((-103 - Z0) / S); col = np.median(h[i - 2:i + 3, a:b], 0); k = int(col.argmin()); up = col > col[k] + 1.5; lo = k - int(np.argmax(up[:k + 1][::-1])) if up[:k + 1].any() else 0; hi = k + int(np.argmax(up[k:])) if up[k:].any() else len(col); r.append(round((hi - lo) * S, 1))
        rows.append((float(u), *r))
    print("ditch width 1.5 m over its floor, x:", " ".join(f"{r[0]:.0f}:" + "/".join(str(v) for v in r[1:]) for r in rows))


if __name__ == "__main__": main()
