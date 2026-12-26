import os, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W, crag_blocks as C, plan
unit = lambda v: np.asarray(v, float) / np.linalg.norm(v)
def frame():
    bed = unit([0.150, 0.980, -0.130]); face = unit([-0.30, 0.13, 0.95]); side = unit([0.90, 0.10, 0.44]); slant = unit([0.62, 0.52, 0.60]); return bed, face, side, slant
def keep_below(s, n, d): return s.trim_by_plane(tuple(-n), float(-d))
def keep_above(s, n, d): return s.trim_by_plane(tuple(n), float(d))
def block(lo, hi): return m.Manifold.cube([float(b - a) for a, b in zip(lo, hi)]).translate([float(a) for a in lo])
def union(l): return m.Manifold.batch_boolean(l, m.OpType.Add) if l else m.Manifold()
def field(X, Z, h, y1):
    n, k = X.shape; a = np.c_[X.ravel(), h.ravel(), Z.ravel()]; b = np.c_[X.ravel(), np.broadcast_to(y1, X.shape).ravel(), Z.ravel()]; V = np.r_[a, b]; q = (np.arange(n - 1)[:, None] * k + np.arange(k - 1)).ravel(); lo = np.r_[np.c_[q, q + k, q + 1], np.c_[q + 1, q + k, q + k + 1]]; N = n * k; hi = lo[:, ::-1] + N; ring = np.r_[np.arange(k - 1), np.arange(n - 1) * k + k - 1, np.arange(n * k - 1, n * k - k, -1), np.arange(n - 1, 0, -1) * k]; r2 = np.roll(ring, -1); s = np.r_[np.c_[ring, r2, ring + N], np.c_[r2, r2 + N, ring + N]]; F = np.r_[lo, hi, s]
    for f in (F, F[:, ::-1]):
        o = m.Manifold(m.Mesh(V.astype(np.float32), f.astype(np.uint32)))
        if o.status() == m.Error.NoError and o.volume() > 0: return o
    raise SystemExit("field failed")
def broken(g, size, flat=0.7):
    L = size * np.array([g.uniform(.8, 1.2), g.uniform(.4, .8) * flat, g.uniform(.5, .95)]) / 2; s = m.Manifold.cube([4 * size] * 3, True); n = int(g.integers(5, 10)); d = g.normal(size=(60, 3)); d /= np.linalg.norm(d, axis=1)[:, None]; pick = [d[0]]
    while len(pick) < n + 1: q = max(d, key=lambda v: min(np.linalg.norm(v - w) for w in pick) * g.uniform(.75, 1)); pick.append(q)
    for q in pick: r = np.linalg.norm(q * L); s = keep_below(s, q, r * g.uniform(.72, 1.02))
    b = s.bounding_box(); k = min(1.0, 1.5 * size / max(b[3] - b[0], b[4] - b[1], b[5] - b[2])); s = s.scale((k, k, k)); return s.rotate([float(g.normal(0, 12)), 0, float(g.normal(0, 12))]).rotate([0, float(g.uniform(0, 360)), 0])
def stone(g, size, flat=0.7):
    if os.environ.get('OLDSTONE') is None: return broken(g, size, flat)
    bed, face, side, slant = frame(); L = size * np.array([g.uniform(.7, 1.25), g.uniform(.4, .85) * flat, g.uniform(.55, 1.0)]) / 2; q = np.array([[i, j, k] for i in (-1, 1) for j in (-1, 1) for k in (-1, 1)], float) * L; q[:, 0] += .35 * g.uniform(-1, 1) * q[:, 1]; q[:, 2] += .35 * g.uniform(-1, 1) * q[:, 1]; q[:, 0] += .4 * g.uniform(-1, 1) * q[:, 2]; s = m.Manifold.hull_points(q.astype(np.float32))
    for _ in range(1 if size < .2 else 2 if size < .4 else g.integers(4, 7)):
        d = unit(g.choice([-1, 1], 3) * g.uniform(.25, 1, 3)); r = np.abs(q @ d).max(); s = keep_below(s, d, r * g.uniform(.58, .88))
    a = g.uniform(0, 360, 3); return s.rotate([g.normal(0, 16), float(a[1]), g.normal(0, 16)])
def frame_of(q):
    t = np.radians(q.get("turn", 0.0)); c, k = np.cos(t), np.sin(t); at = np.array([*q.get("at", (0.0, 0.0))]); up = q.get("up", 0.0); R3 = np.array([[c, 0, -k], [0, 1, 0], [k, 0, c]]); o = np.array([at[0], up, at[1]]); return R3, o
def main():
    src, chips, keep, now, dst, dstchips = sys.argv[1:7]; import crag_places; place = crag_places.PLACES[os.environ.get("PLACE", "a")]; g = np.random.default_rng(int(os.environ.get("SEED", place["seeds"][0]))); x0, x1 = place["span"]; bed, face, side, slant = frame(); R3, o3 = frame_of(place); inside = lambda p: (p - o3) @ R3.T; outside = lambda p: p @ R3 + o3; moved = "turn" in place or "at" in place or "up" in place; P, F, K = W.read(src); P = inside(P) if moved else P
    if moved:
        flat = lambda a: tuple(float(k) for k in inside(np.array([a[0], 0.0, a[1]]))[[0, 2]])
        for w in plan.WALLS.values(): l = [flat(a) for a in w["line"]]; w["line"] = l if l[-1][0] >= l[0][0] else l[::-1]
        for t in plan.TOWERS.values(): t["at"] = flat(t["at"])
    def look(A, x, z, k): x, z = np.asarray(x, float), np.asarray(z, float); q = outside(np.stack([x, np.zeros_like(x), z], -1)) if moved else np.stack([x, x * 0, z], -1); return A[np.round((q[..., 2] + 312) * k).astype(int), np.round((q[..., 0] + 256) * k).astype(int)]
    ahead = place.get('front', 13.0); ahead_at = (lambda v: np.interp(v, *np.array(ahead, float).T)) if isinstance(ahead, (list, tuple)) else (lambda v: np.asarray(v, float) * 0 + ahead); old, kinds = R.solid(m, P, F, K); H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); E = 3 - np.fromfile(keep, "u1").reshape(1153, 1025) / 40.0
    G = .2; X, Z = np.meshgrid(np.arange(x0 - 1, x1 + 1.01, G), np.arange(-9, 16.01, G), indexing="ij"); ray = W.Rays(P, F[(np.abs(P[F][:, :, 0].mean(1) - (x0 + x1) / 2) < (x1 - x0) / 2 + 4.35)], np.array([[x0 - 2, 0, -10], [x1 + 2, 0, 17]]), 1); T = np.zeros(X.shape); land = look(H, X, Z, 4) - o3[1]; e = look(E, X, Z, 2); D = C.far_from_walls(X, Z)
    for i in range(X.shape[0]):
        for j in range(X.shape[1]): h, _ = ray.hits(X[i, j] + .0013, Z[i, j] + .0017, True); T[i, j] = h.max() if len(h) else land[i, j]
    T0 = T.copy()
    for bx0, bx1, bz0, bz1, y in place.get("shave", []): n = frame()[0]; c = np.array([(bx0 + bx1) / 2, y, (bz0 + bz1) / 2]); lid = block((bx0, y - 1, bz0), (bx1, y + 9, bz1)).trim_by_plane(tuple(n), float(n @ c)).as_original(); kinds[lid.original_id()] = 1; old = old - lid; T = np.where((X > bx0) & (X < bx1) & (Z > bz0) & (Z < bz1), np.minimum(T, y), T)
    T = np.where(e < 1.2, land, T); S = nd.gaussian_filter(nd.median_filter(T, 9), (3, 2)); zz = Z[0]; wallz = np.array([zz[np.where((D[i] < .05) & (zz < 6))[0].max()] for i in range(X.shape[0])])
    import crag_body as B
    T1 = T0 if 'toe' in place else T; S1 = nd.gaussian_filter(nd.median_filter(np.where(e < 1.2, land, T1), 9), (3, 2)) if 'toe' in place else S
    M, spot, fall = B.body(X, Z, G, S1, T1, land, wallz, x0, x1, place, R3); print("body", M.num_tri(), M.volume())
    fl = place.get('floor', 5.7); fl = np.interp(X, *np.array(fl, float).T) if isinstance(fl, (list, tuple)) else fl; ap = np.where(S > fl, np.nan, S); near = nd.distance_transform_edt(np.isnan(ap), return_distances=False, return_indices=True); base = nd.gaussian_filter(np.minimum(ap[tuple(near)], land + .1), 4); q = M.to_mesh(); v, t = np.asarray(q.vert_properties)[:, :3].astype(float), np.asarray(q.tri_verts); r2 = W.Rays(v, t, np.array([[x0 - 2, 0, -10], [x1 + 2, 0, 17]]), 1); TM = np.zeros(X.shape)
    for i in range(X.shape[0]):
        for j in range(X.shape[1]): h, _ = r2.hits(X[i, j] + .0013, Z[i, j] + .0017, True); TM[i, j] = h.max() if len(h) else 0
    out = TM < fl - .3; far = nd.distance_transform_edt(out) * G; rnd2 = lambda s, k: nd.gaussian_filter(np.random.default_rng(k).normal(size=X.shape), s) * s * 3.5; hi = np.clip(.75 + .7 * rnd2(11, 31) + .15 * rnd2(5, 32), .1, 1.05); pile = np.maximum(0, hi - far * (.52 + .06 * rnd2(8, 33))); pile = np.where(far > 0, pile, hi); tail = .22 * np.exp(-(far / 3.5) ** 2) * (1 + .6 * rnd2(3, 34)); edge = np.clip((e - 1.6) / 1.2, 0, 1) * np.clip((X - x0) / .8, 0, 1) * np.clip((x1 - X) / .8, 0, 1) * np.clip((ahead_at(X) + .2 - Z) / 2, 0, 1)
    hs = base + (pile + tail + .07 * rnd2(1.8, 35) + .06 * rnd2(3, 36)) * edge + .02; low = T - .05; hs = hs * np.clip(edge * 2, 0, 1) + low * (1 - np.clip(edge * 2, 0, 1)); hs = np.where(edge > .02, hs, low)
    pr = []; col = np.arange(x0, x1 + .01, .5)
    for a in col: i = int(round((a - X[0, 0]) / G)); k0 = np.argmax((zz > wallz[i]) & (e[i] > 2.2)); k = np.where((np.arange(len(zz)) > k0) & ((e[i] < 1.7) | (zz > ahead_at(a))))[0]; k0 = k[0] + int(np.argmax(e[i][k[0]:] > 2.2)) if len(k) and zz[k[0]] < 5.5 and place.get('name') in ('a', 'b') and (e[i][k[0]:k[0] + 20] > 2.2).any() else k0; k = k[k > k0]; pr.append(min(float(ahead_at(a)), float(zz[k[0]]) - .1) if len(k) else float(ahead_at(a)))
    ring = [(a, z) for a, z in zip(col, pr)] + [(x1, -9.0), (x0, -9.0)]; zone = m.Manifold.extrude(m.CrossSection([[(a, -z) for a, z in ring]]), 60).rotate([-90, 0, 0]).translate([0, -20, 0]); strip = []
    for w in plan.WALLS.values():
        for a, b in zip(w["line"], w["line"][1:]):
            a, b = np.array(a, float), np.array(b, float); L = np.hypot(*(b - a))
            if max(a[0], b[0]) > x0 - 5 and min(a[0], b[0]) < x1 + 5 and max(a[1], b[1]) > -20 and L > .05: strip.append(m.Manifold.cube([L + .6, 120, w["thick"] + C.PAD * 2], True).rotate([0, -float(np.degrees(np.arctan2(*(b - a)[::-1]))), 0]).translate([(a[0] + b[0]) / 2, 0, (a[1] + b[1]) / 2]))
    for t in plan.TOWERS.values():
        if x0 - 8 < t["at"][0] < x1 + 8 and t["at"][1] > -20: a = np.linspace(0, 2 * np.pi, 25)[:-1]; strip.append(m.Manifold.hull_points(np.array([(t["at"][0] + (t["radius"] + C.PAD) * np.cos(v), h, t["at"][1] + (t["radius"] + C.PAD) * np.sin(v)) for v in a for h in (-60, 60)], np.float32)))
    core = []
    for w in plan.WALLS.values():
        for a, b in zip(w["line"], w["line"][1:]):
            a, b = np.array(a, float), np.array(b, float); L = np.hypot(*(b - a))
            if max(a[0], b[0]) > x0 - 5 and min(a[0], b[0]) < x1 + 5 and max(a[1], b[1]) > -20 and L > .05: core.append(m.Manifold.cube([L + .6, 120, 30], True).translate([0, 0, -15 + w["thick"] / 2 - 1.1]).rotate([0, -float(np.degrees(np.arctan2(*(b - a)[::-1]))), 0]).translate([(a[0] + b[0]) / 2, 0, (a[1] + b[1]) / 2]))
    core = union(core); plug = union(strip); band = block((x0, -20, -9), (x1, 40, 16)); behind = field(X, Z, np.where(D < .9, np.minimum(T, land) - .45, 60), -30) if False else None
    dz = np.interp(xs0 := X[:, 0], col, nd.gaussian_filter1d(nd.minimum_filter1d(np.array(pr), 3), 1.5, mode='nearest'))[:, None] - Z; kt = B.nigh(place, X); toe = field(X, Z, np.minimum(hs - .2 + .35 * np.maximum(0, dz * kt) ** 2 + .12 * np.maximum(0, dz * kt) ** 4, 70), 80.0)
    print("zone", zone.volume() / 60, "front", np.round(pr[::6], 1)); air = (field(X[::3, ::3], Z[::3, ::3], hs[::3, ::3] - .3, 40.0) ^ zone) - plug; air = air.as_original(); mass = ((M ^ zone) - core) - toe
    lidw = field(X, Z, np.minimum(np.where(e < 1.7, np.minimum(T, land), nd.maximum_filter(T1, 7)) - .06 + 3 * np.minimum(np.maximum(0, D - C.PAD - .1), np.where(Z < 4, np.maximum(0, e - 1.7), 99)), 39.0), 40.0); mass = (mass - lidw).simplify(float(os.environ.get('LAST', .0008))).as_original(); scree = field(X[::3, ::3], Z[::3, ::3], hs[::3, ::3], hs[::3, ::3] - 1.3); scree = ((scree ^ zone) - plug).as_original();
    gw = np.random.default_rng(91); lane, low_ = [], []; track = []
    for wide, line in place.get('ways', []):
        q = inside(np.array(line, float))
        for a, b in zip(q, q[1:]):
            n = max(1, int(np.ceil(np.hypot(*(b - a)[[0, 2]]) / .8))); d = (b - a)[[0, 2]]; d = d / max(1e-6, np.hypot(*d)); s_ = np.array([-d[1], d[0]])
            for i in range(n):
                p0, p1 = a + (b - a) * i / n, a + (b - a) * (i + 1) / n; track.append(p0[[0, 2]]); c = [p0[[0, 2]] - d * .2, p1[[0, 2]] + d * .2]; w = wide / 2 + gw.uniform(0, .12, 2)
                for l, y0, y1 in ((lane, -1.5, 2.3 + gw.uniform(0, .4)), (low_, -1.8, .55)): l.append(m.Manifold.hull_points(np.array([(o[0] + s_[0] * k * w[h], min(p0[1], p1[1]) + y0 if y < 0 else max(p0[1], p1[1]) + y1, o[1] + s_[1] * k * w[h]) for o in c for h, k in enumerate((-1, 1)) for y in (-1, 1)], np.float32)))
    if lane: C_ = union(lane); mass = (mass - C_).as_original(); scree = (scree - C_).as_original(); air = (air - union(low_)).as_original()
    track = np.array(track); kinds.update({air.original_id(): 1, mass.original_id(): 1, scree.original_id(): 8}); under = field(X[::6, ::6], Z[::6, ::6], np.full(hs[::6, ::6].shape, -2.6), np.minimum(nd.minimum_filter(hs, 9)[::6, ::6] - .35, 3.6)); small = m.Manifold.extrude(m.CrossSection([[(np.clip(a, x0 + .15, x1 - .15), -(z - .25)) for a, z in ring[:-2]] + [(x1 - .15, 8.8), (x0 + .15, 8.8)]]), 60).rotate([-90, 0, 0]).translate([0, -20, 0]); under = ((under ^ small) - core).as_original(); kinds[under.original_id()] = 1; r = ((old - air) + mass) + scree + under
    if os.environ.get("DUMP"):
        for name, o in (("body", M), ("mass", mass), ("whole", r)): q = o.to_mesh(); v = np.asarray(q.vert_properties)[:, :3].astype("<f8"); t = np.asarray(q.tri_verts).astype("<i4"); open(os.environ["DUMP"] + name + ".vmsh", "wb").write(b"VMSH" + np.array([len(v), len(t)], "<u4").tobytes() + v.tobytes() + t.tobytes() + np.ones(len(t), "u1").tobytes() + np.zeros(len(t), "<i4").tobytes())
    parts = r.decompose(); big = max(parts, key=lambda v: v.num_tri()); r = big if len(parts) > 1 else r; print("loose pieces off", len(parts) - 1, sum(p.num_tri() for p in parts) - big.num_tri(), "triangles", old.num_tri(), "to", r.num_tri(), r.status(), "mass", mass.num_tri(), "scree", scree.num_tri()); R.save(m, r, kinds, dst, True, .0003); import subprocess; print(subprocess.run([os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../Build/Form/tmp/rock_untangle'), dst, dst, str(x0 - .4), str(x1 + .4), '-9', '15.5'], capture_output=True, text=True, check=True).stdout.strip())
    if moved: Pq, Fq, Kq = W.read(dst); Pq = outside(Pq); open(dst, "wb").write(b"VMSH" + np.array([len(Pq), len(Fq)], "<u4").tobytes() + Pq.astype("<f8").tobytes() + Fq.astype("<i4").tobytes() + Kq.astype("u1").tobytes() + np.zeros(len(Fq), "<i4").tobytes())
    cp, cf, ck = W.read(chips); cp = inside(cp) if moved else cp; c = cp[cf].mean(1); i = np.clip(np.round((c[:, 0] - X[0, 0]) / G).astype(int), 0, X.shape[0] - 1); lim = np.interp(c[:, 0], col, pr); gone = (c[:, 0] > x0) & (c[:, 0] < x1) & (c[:, 2] > -9) & (c[:, 2] < lim + .3); lab = np.arange(len(cp))
    while True:
        n = lab.copy(); q = lab[cf].min(1); [np.minimum.at(n, cf[:, k], q) for k in range(3)]
        if (n == lab).all(): break
        lab = n
    bad = np.unique(lab[cf[gone][:, 0]]); hold = ~np.isin(lab[cf[:, 0]], bad); VV, FF, KK = [cp], [cf[hold]], [ck[hold]]; o = len(cp); q = r.to_mesh(); v, t = np.asarray(q.vert_properties)[:, :3].astype(float), np.asarray(q.tri_verts); t = t[(v[t][:, :, 0].max(1) > x0 - 2) & (v[t][:, :, 0].min(1) < x1 + 2)]; r3 = W.Rays(v, t, np.array([[x0 - 2, 0, -10], [x1 + 2, 0, 19]]), 1); put = []; count = [0, 0]
    def lay(size, x, z, sink, kind, made=None):
        nonlocal o
        s = made if made is not None else stone(g, size); h, _ = r3.hits(x + .0013, z + .0017, True); eg = float(look(E, x, z, 2)); y = h.max() if len(h) else -9; y = max(y, float(look(H, x, z, 4) - o3[1]) if eg < 1.1 else -9)
        if len(track) and np.hypot(track[:, 0] - x, track[:, 1] - z).min() < 1.0 + size * .5: return
        if y < -5 or y > 9.0 or C.far_from_walls(np.array(x), np.array(z)) < 2.0: return
        w = max(.08, size * .3); ring = [r3.hits(x + a * w + .0013, z + c * w + .0017, True)[0] for a, c in ((1, 0), (-1, 0), (0, 1), (0, -1))]
        if eg > 1.6 and (min(len(v) for v in ring) == 0 or max(abs(v.max() - y) for v in ring) > w * 1.15): return
        b = s.bounding_box(); s = s.translate([x, float(y - b[1] - (b[4] - b[1]) * sink), z]); q = s.to_mesh(); v = np.asarray(q.vert_properties)[:, :3].astype(float); t = np.asarray(q.tri_verts); VV.append(v); FF.append(t + o); KK.append(np.full(len(t), kind, ck.dtype)); o += len(v); put.append((x, z, size)); count[0] += 1; count[1] += len(t)
    rim = lambda x, y: next((zz[k] for k in range(len(zz)) if zz[k] > wallz[int(np.clip(round((x - X[0, 0]) / G), 0, X.shape[0] - 1))] + .5 and TM[int(np.clip(round((x - X[0, 0]) / G), 0, X.shape[0] - 1)), k] < y), 0)
    dens = nd.gaussian_filter(np.random.default_rng(77).uniform(size=400), 9); dens = (dens - dens.min()) / np.ptp(dens)
    room = (1.0 if x1 - x0 > 29 else (x1 - x0) / 29.3) * place.get('stones', 1.0)
    def wedge(w, h, d):
        q = np.array([[i * w, j * h, k * d] for i in (-.5, .5) for j in (-.5, .5) for k in (-.5, .5)]) * g.uniform(.7, 1.1, (8, 3)); s = m.Manifold.hull_points(q.astype(np.float32))
        for _ in range(3): n = unit(g.choice([-1, 1], 3) * g.uniform(.3, 1, 3)); s = keep_below(s, n, np.abs(q @ n).max() * g.uniform(.6, .85))
        return s.rotate([float(g.normal(0, 14)), 0, float(g.normal(0, 14))]).rotate([0, float(g.uniform(0, 360)), 0])
    for w, h, d in ((1.7, .8, 1.2), (1.2, .55, .9), (.9, .45, .7))[:3 if room > .7 else 2]:
        x = fall + g.normal(0, 1.2); lay(max(w, d), x, rim(x, 5.6) + g.uniform(.5, 2.8), .3, 5, stone(g, max(w, d), 1.0))
    for x, y, w, h, d in sorted([v for v in spot if x0 + .6 < v[0] < x1 - .6 and v[1] > 5.2 and v[2] > .3], key=lambda v: -v[2] * v[3] * v[4])[:round(24 * room)]: d = max(d * 1.3, .5 * h); x = float(np.clip(x + g.normal(0, .35), x0 + .4, x1 - .4)); lay(max(w, h, d), x, rim(x, 5.5) + g.gamma(1.6, .6), .45, 4, wedge(w, h, d) if g.random() < .3 else stone(g, max(w, h, d)))
    for n, lo, hi, a, reach, sink in ((round(7 * room), .8, 1.3, 1.6, 2.4, .5), (round(60 * room), .35, .8, 1.5, 2.4, .48), (round(230 * room), .16, .35, 1.8, 3.2, .42), (round(120 * room), .10, .16, 1.8, 3.4, .35)):
        k = 0; tries = 0
        while k < n and tries < 9000:
            tries += 1; x = g.uniform(x0 + .4, x1 - .4)
            if g.random() > .12 + dens[int((x - x0) / (x1 - x0) * 399)] ** 1.5: continue
            z = rim(x, 5.4) + (g.gamma(1.6, reach / 2.4) if hi > .4 else g.exponential(reach) + .05); size = float(np.clip(lo * (1 + g.pareto(a) * .5), lo, hi))
            if z > 15 or any((x - p[0]) ** 2 + (z - p[1]) ** 2 < (.42 * (size + p[2])) ** 2 for p in put if p[2] > .3): continue
            lay(size, x, z, sink * g.uniform(.6, 1.5), 4 if size < .5 else 5); k += 1
    for _ in range(round(160 * room)):
        x = g.uniform(x0 + .4, x1 - .4); lay(g.uniform(.08, .3), x, rim(x, g.uniform(5.6, 8.6)) - g.uniform(.05, .3), .2, 4)
    P2, F2, K2 = outside(np.concatenate(VV)) if moved else np.concatenate(VV), np.concatenate(FF), np.concatenate(KK); open(dstchips, "wb").write(b"VMSH" + np.array([len(P2), len(F2)], "<u4").tobytes() + P2.astype("<f8").tobytes() + F2.astype("<i4").tobytes() + K2.astype("u1").tobytes() + np.zeros(len(F2), "<i4").tobytes()); print("old stones off", int((~hold).sum()), "triangles; new stones", count)
if __name__ == "__main__": main()
