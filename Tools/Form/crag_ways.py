import os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R
BEDS = []; CLEAR = []
def bearing(C, D, p, used, half, rng):
    import crag_blocks as K
    if not BEDS: BEDS.append(K.Beds())
    beds, cells = BEDS[0], {}
    for i in np.flatnonzero(used):
        n = np.array([-D[i, 2], 0, D[i, 0]])
        for o in np.linspace(-half - .32, half + .32, 6):
            for y in np.arange(p[i] - 2.7, p[i] - .3, .25): c = beds.key(K.B @ (np.array([C[i, 0], y, C[i, 2]]) + n * o)); cells[c] = min(cells.get(c, 1e9), p[i])
    out = []
    for c, top in cells.items():
        g = K.rng_of(8, *c); b = beds.box(c); q = b + np.array([-.01, .01]); far = max(abs(q[0, 1] - q[0, 0]), abs(q[1, 1] - q[1, 0])); mid = q.mean(1); near = C[:, [0, 2]] - (mid @ K.B)[[0, 2]]; i = int(np.argmin((near ** 2).sum(1))); r = m.Manifold.hull_points((np.array([[q[0, x], q[1, y], q[2, z]] for x in (0, 1) for y in (0, 1) for z in (0, 1)]) @ K.B).astype(np.float32)); n = np.array([-D[i, 2], 0, D[i, 0]])
        for sg in (-1, 1): v = n * sg + np.array([0, g.uniform(-.05, .22), 0]) + g.normal(0, .06, 3); v /= np.linalg.norm(v); at = np.array([C[i, 0], p[i], C[i, 2]]) + n * sg * (half + g.uniform(.24, .62)); r = r.trim_by_plane(tuple(-v), float(-(v @ at)))
        if not r.is_empty(): r = r.trim_by_plane((0, -1, 0), float(-(top - .02)))
        if not r.is_empty(): out.append(r)
    return out
WAYS = {"ravine-floor": (0.65, 0.40, 0.55, False), "postern": (0.85, 0.165, 0.25, True), "screepass": (0.75, 0.165, 0.25, True), "water": (0.75, 0.36, 0.5, False), "water-path": (0.75, 0.36, 0.5, False), "gully-path": (0.65, 0.40, 0.55, False)}
def read(p):
    b = open(p, "rb").read(); n, t = (int(v) for v in np.frombuffer(b, "<u4", 2, 4)); P = np.frombuffer(b, "<f8", 3 * n, 12).reshape(-1, 3); F = np.frombuffer(b, "<i4", 3 * t, 12 + 24 * n).reshape(-1, 3); return P, F, np.frombuffer(b, "u1", t, 12 + 24 * n + 12 * t)
class Rays:
    def __init__(s, P, F, line, wide=3):
        T = P[F]; lo, hi = T.min(1), T.max(1); k = (hi[:, 0] > line[:, 0].min() - wide) & (lo[:, 0] < line[:, 0].max() + wide) & (hi[:, 2] > line[:, 2].min() - wide) & (lo[:, 2] < line[:, 2].max() + wide); s.T, s.lo, s.hi = T[k], lo[k], hi[k]; s.box = {}
        for i, (a, b) in enumerate(zip(np.floor(s.lo[:, [0, 2]]).astype(int), np.floor(s.hi[:, [0, 2]]).astype(int))):
            for x in range(a[0], b[0] + 1):
                for z in range(a[1], b[1] + 1): s.box.setdefault((x, z), []).append(i)
    def hits(s, x, z, faces=False):
        k = np.array(s.box.get((int(np.floor(x)), int(np.floor(z))), []), int)
        if not len(k): return (k.astype(float), k.astype(bool)) if faces else k.astype(float)
        A, B, C = s.T[k, 0], s.T[k, 1], s.T[k, 2]; q = (B[:, 0] - A[:, 0]) * (C[:, 2] - A[:, 2]) - (C[:, 0] - A[:, 0]) * (B[:, 2] - A[:, 2]); q = np.where(np.abs(q) < 1e-12, 1e12, q); u = ((x - A[:, 0]) * (C[:, 2] - A[:, 2]) - (C[:, 0] - A[:, 0]) * (z - A[:, 2])) / q; v = ((B[:, 0] - A[:, 0]) * (z - A[:, 2]) - (x - A[:, 0]) * (B[:, 2] - A[:, 2])) / q; k = (u >= -1e-9) & (v >= -1e-9) & (u + v <= 1 + 1e-9) & (np.abs(q) < 1e11); h = A[k, 1] + u[k] * (B[k, 1] - A[k, 1]) + v[k] * (C[k, 1] - A[k, 1]); o = np.argsort(h); return (h[o], (q[k] < 0)[o]) if faces else h[o]
    def floor(s, x, y, z):
        h, up = s.hits(x, z, True); tops, lids = h[up], h[~up]
        if not len(tops): return np.nan
        ok = np.array([not ((lids > t + 0.03) & (lids < t + 1.7)).any() and not ((tops > t + 0.03) & (tops < t + 1.7)).any() for t in tops]); return float(tops[np.argmin(np.where(ok, np.abs(tops - y), 99) if ok.any() else np.abs(tops - y))])
def lines(notes, name):
    out = [np.array(l.split()[4:], float).reshape(-1, 3) for l in open(notes) if l.startswith("road " + name + " ")]; return out
def sample(rays, road, half):
    d = np.r_[0, np.cumsum(np.hypot(*np.diff(road[:, [0, 2]], axis=0).T))]; S = np.arange(0, d[-1], 0.1); C = np.c_[[np.interp(S, d, road[:, k]) for k in range(3)]].T; D = np.gradient(C, axis=0)
    for k in (0, 2): D[:, k] = np.convolve(np.pad(D[:, k], 3, mode="edge"), np.ones(7) / 7, "valid")
    D /= np.maximum(1e-9, np.hypot(D[:, 0], D[:, 2]))[:, None]; O = np.linspace(-half, half, 5); return S, C, D, np.array([[rays.floor(c[0] - e[2] * o, c[1], c[2] + e[0] * o) for o in O] for c, e in zip(C, D)])
def tell(name, Y, limit):
    s = np.nanmax(np.abs(np.diff(Y, axis=0)), axis=1, initial=0); print(f"  {name}: over the full width highest step in 10 cm {s.max():.2f} m, places over {limit}: {int((s > limit + 0.01).sum())} of {len(s)}, on rock {np.mean(~np.isnan(Y)):.0%}")
def blocks(C, D, p, need, half, rise, deep, rng, spots=()):
    fill, air, a = [], [], 0; need = need.copy()
    if deep == 2.6 and need.any(): low = bearing(C, D, p, need, half, rng); deep = .5; fill += [one(low) - one(CLEAR)] if CLEAR and low else low
    for i in spots:
        k = np.abs(np.arange(len(p)) - i) * 0.1 < half + 0.10
        if not need[k].any(): continue
        for out, lo, hi, r in ((fill, p[i] - deep, p[i], half + 0.70), (air, p[i] + 0.012, p[i] + 2.15, half + 0.64)):
            w = np.sort(rng.uniform(0, 2 * np.pi, 5)); w = np.r_[np.arange(9) * 2 * np.pi / 9, w]; q = np.c_[C[i, 0] + r * np.cos(w), C[i, 2] + r * np.sin(w)]; out.append(m.Manifold.hull_points(np.array([(x, y, z) for x, z in q for y in (lo, hi)], np.float32)))
        need[k] = False
    while a < len(p) - 2:
        if not need[a]: a += 1; continue
        top = rise * rng.uniform(0.72, 0.92); b = a + 2
        while b < len(p) - 1 and need[b] and abs(p[b + 1 if b + 1 < len(p) else b] - p[a]) < top and b - a < 11: b += 1
        b = min(b, len(p) - 1); h = p[(a + b) // 2]
        for out, lo, hi, gap, over in ((fill, h - deep, h, 0.22, 0.03), (air, h + 0.012, h + 2.15, 0.10, 0.015)):
            pts = []
            for i, t in ((a, -1), (b, 1)):
                n = np.array([-D[i, 2], D[i, 0]]); c = C[i, [0, 2]] + D[i, [0, 2]] * t * over
                for side in (-1, 1): x = c + n * side * (half + gap + rng.uniform(0, 0.08)); tilt = rng.uniform(-0.012, 0.012) * rise / 0.17 if out is fill else 0; pts += [(x[0], lo, x[1]), (x[0], hi + tilt, x[1])]
            out.append(m.Manifold.hull_points(np.array(pts, np.float32)))
        a = b
    return fill, air
def sharp(D, S):
    turn = np.abs(np.gradient(np.unwrap(np.arctan2(D[:, 2], D[:, 0])), S)); out = []
    for i in np.argsort(-turn):
        if turn[i] < 0.9: break
        if all(abs(i - j) > 20 for j in out): out.append(i)
    return turn, sorted(out)
def one(v): return m.Manifold.batch_boolean(v, m.OpType.Add).as_original()
def main():
    src, notes, keep, dst, now = sys.argv[1:6]; H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); P, F, K = read(src); s, kinds = R.solid(m, P, F, K); E = 3 - np.fromfile(keep, "u1").reshape(1153, 1025) / 40.0; rng = np.random.default_rng(21); todo, kept = [], None
    at = lambda C: np.array([E[int(round((c[2] + 312) * 2)), int(round((c[0] + 256) * 2))] for c in C]); wide = lambda k, w: np.convolve(k, np.ones(2 * w + 1), "same") > 0; calm = lambda p: np.convolve(np.pad(p, 4, mode="edge"), np.ones(9) / 9, "valid")
    for name, (half, rise, tread, deck) in WAYS.items():
        for road in lines(notes, name):
            S, C, D, Y = sample(Rays(P, F, road), road, half); on = (~np.isnan(Y)).sum(1) >= 3
            if on.sum() < 20: continue
            if name == "screepass": C[:, 1] = [H[int(round((c[2] + 312) * 4)), int(round((c[0] + 256) * 4))] for c in C]
            tell("before " + name, Y, rise); todo.append((name, road, half, rise)); y = np.nanmedian(Y, 1); y = np.where(np.abs(y - C[:, 1]) < 0.3, y, C[:, 1]) if deck else np.where(np.isnan(y), C[:, 1], y); y = np.where((S < 2.6) & (np.abs(y - C[:, 1]) > .1), C[:, 1], y) if name in ("water", "water-path") and C[0, 1] > 5 else y; g = (0.97 if deck else 0.92) * rise / tread; e = at(C); turn, spots = sharp(D, S); run = 0.1 * np.clip(1 - 1.15 * half * turn, 0.05, 1)
            for i in spots if deck else (): run[np.abs(np.arange(len(S)) - i) * 0.1 < half + 0.40] = 0
            T = np.r_[0, np.cumsum(run)[:-1]]; dist = np.abs(T[:, None] - T[None]); p = calm(0.5 * ((y[None] - g * dist).max(1) + (y[None] + g * dist).min(1))); hold = e < 1.3
            if deck and hold.any(): p = np.clip(p, (C[hold, 1][None] - g * dist[:, hold]).max(1), (C[hold, 1][None] + g * dist[:, hold]).min(1))
            jump = np.r_[0, np.nanmax(np.abs(np.diff(np.where(np.isnan(Y), y[:, None], Y), axis=0)), axis=1)]; need = (jump > rise + 0.01) | (np.nanmax(np.abs(np.where(np.isnan(Y), p[:, None], Y) - p[:, None]), 1) > (0.75 * rise if deck else 0.9 * rise + 0.05)); need = wide(need, 8) & on & (e > (0.6 if deck else 1.0))
            fill, air = blocks(C, D, p, need, half, rise, 2.6 if deck else 1.1, rng, spots if deck else ()); print("  cut steps", len(fill))
            if not fill: continue
            if name == "ravine-floor":
                for i in range(0, len(S) - 5, 5):
                    j = i + 5; n = [np.array([-D[k, 2], D[k, 0]]) for k in (i, j)]; CLEAR.append(m.Manifold.hull_points(np.array([(C[k, 0] + q[0] * o, p[k] + h, C[k, 2] + q[1] * o) for k, q in zip((i, j), n) for o in (-half - .12, half + .12) for h in (.05, 2.2)], np.float32)))
            f, a = one(fill), one(air); s = (s - a) + (f - a); kinds.update({f.original_id(): 17, a.original_id(): 17})
            if name == "postern": kept = (f, a)
            R.save(m, s, kinds, dst, False); P, F, _ = read(dst)
    R.save(m, s, kinds, dst, False); half, rise, tread, _ = WAYS["ravine-floor"]
    if kept:
        P, F, _ = read(dst); more = []
        for name, road, *_ in [t for t in todo if t[0] == "ravine-floor"]:
            S, C, D, Y = sample(Rays(P, F, road), road, half); ok = (~np.isnan(Y)).sum(1) >= 3; hi = np.where(ok, np.nanmax(np.where(np.isnan(Y), -99, Y), 1), -99); lo = np.where(ok, np.nanmin(np.where(np.isnan(Y), 99, Y), 1), 99); bad = np.r_[False, np.nanmax(np.nan_to_num(np.abs(np.diff(Y, axis=0))), 1) > rise + 0.04]; near = wide(bad, 40); g = 0.85 * rise / tread; p = (np.where(near, hi, -99)[None] - g * np.abs(S[:, None] - S[None])).max(1); need = ok & near & (p - lo > 0.2); more.append(blocks(C, D, p, need, half, rise, 2.7, rng))
        fill, air = [v for q in more for v in q[0]], [v for q in more for v in q[1]]; print("  ravine up to the postern:", len(fill))
        if fill: f, a = one(fill) - kept[1], one(air) - kept[0]; f, a = f.as_original(), a.as_original(); s = (s - a) + (f - a); kinds.update({f.original_id(): 17, a.original_id(): 17}); R.save(m, s, kinds, dst, False)
    P, F, _ = read(dst)
    for name, road, half, rise in todo: tell("after " + name, sample(Rays(P, F, road), road, half)[3], rise)
if __name__ == "__main__": main()
