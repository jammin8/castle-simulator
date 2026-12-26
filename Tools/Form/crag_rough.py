import os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W


def edges(P, F, least=.35):
    n = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]]); a = np.linalg.norm(n, axis=1); n = n / np.maximum(a, 1e-12)[:, None]; seen = {}; out = []
    for t, f in enumerate(F):
        for i in range(3):
            a_, b_ = int(f[i]), int(f[(i + 1) % 3]); o = seen.pop((b_, a_), None)
            if o is None: seen[(a_, b_)] = t
            elif n[t] @ n[o] < 1 - least: out.append((P[a_], P[b_], n[t] + n[o], np.linalg.norm(P[a_] - P[b_])))
    return out, n, a / 2


def rough(g, s):
    q = s.to_mesh(); P, F = np.asarray(q.vert_properties)[:, :3].astype(float), np.asarray(q.tri_verts); size = float(np.cbrt(max(s.volume(), 1e-6))); rim, n, area = edges(P, F); cut = []
    if not rim: return s
    long = np.array([e[3] for e in rim]); count = int(np.clip(long.sum() / (.45 * size), 8, 34)); pick = g.choice(len(rim), count, p=long / long.sum())
    for k in pick:
        a, b, up, l = rim[k]; up = up / (np.linalg.norm(up) + 1e-9); w = size * g.choice([.09, .15, .26], p=[.45, .35, .2]) * g.uniform(.7, 1.3); c = a + (b - a) * g.uniform(.05, .95) + up * w * g.uniform(.25, .6); t = (b - a) / max(l, 1e-9); s_ = np.cross(up, t); p = g.normal(size=(9, 3)); p /= np.linalg.norm(p, axis=1)[:, None]; p = p * np.array([g.uniform(1.2, 2.6), .8, .9]) * w; cut.append(m.Manifold.hull_points((c + p[:, :1] * t + p[:, 1:2] * up + p[:, 2:] * s_).astype(np.float32)))
    top = np.argsort(-area)
    for f in top[:int(g.integers(1, 3))]:
        v = P[F[f]]; u = v[1] - v[0]; u /= np.linalg.norm(u) + 1e-9; r = np.cross(n[f], u); mid = P[np.unique(F[(n @ n[f]) > .995])]; lo, hi = [(mid @ d).min() for d in (u, r)], [(mid @ d).max() for d in (u, r)]; h = n[f] @ v[0]
        for _ in range(int(g.integers(7, 13))): w = size * g.uniform(.16, .38); c = u * g.uniform(lo[0], hi[0]) + r * g.uniform(lo[1], hi[1]) + n[f] * h; tilt = g.normal(0, .16, 2); a = n[f] + tilt[0] * u + tilt[1] * r; a /= np.linalg.norm(a); e1 = np.cross(a, g.normal(size=3)); e1 /= np.linalg.norm(e1); e2 = np.cross(a, e1); ang = np.sort(g.uniform(0, 2 * np.pi, 6)); ring = np.concatenate([c + (np.cos(ang)[:, None] * e1 + np.sin(ang)[:, None] * e2) * w * g.uniform(.6, 1.1, (6, 1)) - a * size * g.uniform(.01, .045), c + (np.cos(ang)[:, None] * e1 + np.sin(ang)[:, None] * e2) * w * 1.3 + a * w]); cut.append(m.Manifold.hull_points(ring.astype(np.float32)))
    r = s - m.Manifold.batch_boolean(cut, m.OpType.Add); parts = r.decompose(); r = max(parts, key=lambda k: k.volume()).simplify(.004) if parts else s; return r if r.status() == m.Error.NoError and r.volume() > .6 * s.volume() else s


def split(g, s):
    b = np.array(s.bounding_box()); mid, h = (b[:3] + b[3:]) / 2, (b[3:] - b[:3]) / 2; whole = s; n = np.array([.150, .980, -.130]); n /= np.linalg.norm(n)
    for _ in range(int(g.integers(2, 4))):
        a = np.array([np.cos(t := g.uniform(0, 2 * np.pi)), 0, np.sin(t)]); a -= n * (a @ n); a /= np.linalg.norm(a); c = np.cross(n, a); up = g.choice([1, 1, -1]); e = np.array([h.max() * 1.5, h[1] * 1.5, h.max() * 1.5]); at = mid + a * (np.abs(a * h).sum() * g.uniform(.15, .65) + e[0]) + n * up * (h[1] * g.uniform(.0, .55) + e[1]) + c * h.max() * g.uniform(-.9, .9) * (g.random() < .5); M = np.c_[np.stack([a, n, c], 1), at]; r = s - m.Manifold.cube(tuple(2 * e), True).transform(M)
        if not r.is_empty(): r = max(r.decompose(), key=lambda k: k.volume()); s = r if r.volume() > .5 * whole.volume() else s
    return s


def main():
    src, dst, box, least = sys.argv[1], sys.argv[2], list(map(float, sys.argv[3].split(","))), float(sys.argv[4]); g = np.random.default_rng(15); P, F, K = W.read(src); body, kinds = R.solid(m, P, F, K); parts = body.decompose(); out, done, was, now = [], 0, 0, 0
    for s in parts:
        b = np.array(s.bounding_box()); c = (b[:3] + b[3:]) / 2
        if box[0] < c[0] < box[1] and box[2] < c[2] < box[3] and np.sort(b[3:] - b[:3])[1] > least: r = rough(g, split(g, s)); done += r is not s; was += s.num_tri(); now += r.num_tri(); s = r
        out.append(s)
    V, T, o = [], [], 0
    for s in out: q = s.to_mesh64(); v, f = np.asarray(q.vert_properties)[:, :3], np.asarray(q.tri_verts).astype(int); w = np.arange(len(v)); w[np.asarray(q.merge_from_vert).astype(int)] = np.asarray(q.merge_to_vert).astype(int); used, f = np.unique(w[f], return_inverse=True); V.append(v[used]); T.append(f.reshape(-1, 3) + o); o += len(used)
    V, T = np.vstack(V), np.vstack(T); open(dst, "wb").write(b"VMSH" + np.array([len(V), len(T)], "<u4").tobytes() + V.astype("<f8").tobytes() + T.astype("<i4").tobytes() + np.full(len(T), max(set(kinds.values()), key=list(kinds.values()).count), "u1").tobytes() + np.zeros(len(T), "<i4").tobytes()); print("stones", len(parts), "roughened", done, "triangles", was, "to", now, "all", len(T))


if __name__ == "__main__": main()
