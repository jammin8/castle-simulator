import os, subprocess, tempfile, time
import numpy as np, manifold3d as m
from scipy import ndimage as nd
from scipy.spatial import cKDTree
unit = lambda v: np.asarray(v, float) / np.linalg.norm(v)
num = lambda k, d: float(os.environ.get(k, d))
bed = unit([0.150, 0.980, -0.130]); face = unit([-0.30, 0.13, 0.95]); side = unit([0.90, 0.10, 0.44])

step = lambda d, w: np.clip(d / w + .5, 0, 1)
def surface(A, mat, count):
    fd, a = tempfile.mkstemp(suffix=".vox"); os.close(fd); b = a + ".out"
    with open(a, "wb") as f: f.write(np.array(A.shape, "<i4").tobytes()); f.write(mat.astype("<f8").tobytes()); f.write(A.astype("<f4").tobytes())
    tool = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../Build/Form/tmp/rock_mesh"); said = subprocess.run([tool, a, b, str(count), "1"], capture_output=True, text=True, check=True).stdout.strip(); raw = open(b, "rb").read(); os.remove(a); os.remove(b); n = np.frombuffer(raw, "<i4", 2); P = np.frombuffer(raw, "<f8", n[0] * 3, 8).reshape(-1, 3); T3 = np.frombuffer(raw, "<i4", n[1] * 3, 8 + n[0] * 24).reshape(-1, 3)
    for t in (T3, T3[:, ::-1]):
        M = m.Manifold(m.Mesh(P.astype(np.float32), t.astype(np.uint32)))
        if M.status() == m.Error.NoError and M.volume() > 0: return max(M.decompose(), key=lambda q: q.volume()), said
    raise SystemExit("surface failed " + str(M.status()))
def boulder(g, w, h, d, count=300):
    q = .03; n = [int(np.ceil(k * 1.15 / q)) + 6 for k in (w, h, d)]; X, Y, Z = [(np.arange(k) - (k - 1) / 2) * q for k in n]; X, Y, Z = np.meshgrid(X, Y, Z, indexing="ij"); lump = lambda k: (lambda r: nd.zoom(r / r.std(), [a / b for a, b in zip(n, r.shape)], order=1))(nd.gaussian_filter(g.normal(size=tuple(int(a * q / k * 2) + 4 for a in n)), .8)); X = X + .03 * lump(.5); Z = Z + .03 * lump(.5); Y = Y + .02 * lump(.6); F = np.minimum(np.minimum(w / 2 - np.abs(X + g.uniform(-.25, .25) * Y), h / 2 - np.abs(Y)), d / 2 - np.abs(Z + g.uniform(-.3, .3) * Y)); y = -h / 2
    while y < h / 2:
        t = g.uniform(.1, .32); k = (Y >= y) & (Y < y + t)
        for A, s, l in ((X, 1, w), (X, -1, w), (Z, 1, d), (Z, -1, d)): F = np.where(k, np.minimum(F, l / 2 - s * A - abs(g.normal(0, .06))), F)
        y += t
    for _ in range(7): e = unit(g.choice([-1, 1], 3) * g.uniform(.2, 1, 3)); far = (np.abs(e) * [w, h, d]).sum() / 2; F = np.minimum(F, far * g.uniform(.62, .85) - (X * e[0] + Y * e[1] + Z * e[2]) + .02 * lump(.25))
    A = np.clip(F / q + .5, 0, 1); A = nd.gaussian_filter(A, .6); A[:2] = A[-2:] = 0; A[:, :2] = A[:, -2:] = 0; A[:, :, :2] = A[:, :, -2:] = 0; o = -(np.array(n) - 1) / 2 * q; return surface(A, np.c_[np.eye(3) * q, o], count)[0]
FIELD = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../Build/Form/tmp/' + os.environ.get('FIELDS', 'r14') + '-field-%s.npz')
nigh = lambda place, x: np.interp(x, *np.array(place['toe'], float).T) if 'toe' in place else np.ones_like(np.asarray(x, float))
def thick(l):
    if not num('BEDMIN', 0): return l
    k = []
    for a in l:
        if not k or a - k[-1] > num('BEDMIN', 0): k.append(a)
    return k
def weathered(D, g, vox, rise):
    def lump(gap):
        k = vox * 2.6 / gap; w = nd.gaussian_filter(g.normal(size=tuple(int(n * k) + 4 for n in D.shape)), .9).astype(np.float32); w /= w.std(); r = np.empty(D.shape, np.float32); y, z = np.meshgrid(np.arange(D.shape[1], dtype=np.float32) * k + 1, np.arange(D.shape[2], dtype=np.float32) * k + 1, indexing='ij')
        for a in range(0, D.shape[0], 32): x = np.arange(a, min(a + 32, D.shape[0]), dtype=np.float32) * k + 1; r[a:a + 32] = nd.map_coordinates(w, [np.broadcast_to(x[:, None, None], (len(x), *y.shape)), np.broadcast_to(y, (len(x), *y.shape)), np.broadcast_to(z, (len(x), *y.shape))], order=1, output=np.float32)
        return r
    from scipy.special import ndtri
    far = lambda k: (ndtri(np.clip(nd.gaussian_filter(D, k, truncate=3), .002, .998)) * k).astype(np.float32)
    big = np.clip(lump(1.1), -1.4, 1.4); a = np.minimum(far(num('BLUR', .7)), far(2.6) + num('WORN', .7) + .5 * big); wide = far(3.2); under = sum(np.gradient(wide, axis=k) * u for k, u in enumerate(rise)).astype(np.float32)
    fresh = np.clip(.5 + 1.5 * (.62 * lump(1.7) + 1.1 * np.clip(under, -.6, .8) - num('FRESH', .42)), 0, 1); a = a + (far(.42) - a) * fresh; mid, small = lump(.42), lump(.2); knob = num('KNOB', 1) * np.clip(.65 + .4 * big, .15, 1.3) * (1 - .88 * fresh)
    print('fresh share', round(float(fresh[np.abs(a) < 1].mean()), 2)); a += knob * (.55 * mid + .28 * small - .8 * np.maximum(0, mid - 1.2) - .6 * np.maximum(0, small - 1.6)); return np.clip(.5 + a / 3.2, 0, 1)
def body(X, Z, G, S, T, land, wallz, x0, x1, place, R3):
    b = R3 @ bed if abs(R3[0, 0] - 1) > 1e-9 else bed; e1 = unit(np.cross(b, face)); e1 = e1 * np.sign(e1[0]); e2 = unit(np.cross(face, e1)); e2 = e2 * np.sign(e2[1]); out = np.cross(b, side); out = unit(out) * np.sign(out @ face); mid = -13.0 if x0 == -28.3 else (x0 + x1) / 2; home = np.array([mid, 6., 0.]); half = (x1 - x0) / 2 - 14.65; ul, ur = -18.5 - half, 21.0 + half; bl, bh = place.get("brow", (9.3, 11.1))
    wide_ = (ur - ul) / 39.5; t0 = time.time(); g = np.random.default_rng(int(num("SEED", place["seeds"][1]))); fine = num('FINE', .0325); rough = num('LARGE', 0) == 0; vox = fine * 2; u = np.arange(ul, ur, fine); high = place.get('high', 7.2); v = np.arange(-5.6, high, fine); s = np.arange(-4.5, place.get('reach', 12.0) + .5, vox); u = u[:len(u) // 2 * 2]; v = v[:len(v) // 2 * 2]; nu, nv = len(u), len(v); U, V = np.meshgrid(u, v, indexing="ij")
    line = lambda r, n, k: np.interp(np.linspace(0, n - 1, len(u) if k == 0 else len(v)), np.arange(n), r)
    def wave(k, reach): r = nd.gaussian_filter1d(g.normal(size=len(u) + len(v) if k is None else (len(u) if k == 0 else len(v))), reach / fine); return r / r.std()
    def cloud(a, b): r = nd.zoom(nd.gaussian_filter(g.normal(size=(int(nu * fine / a * 3) + 4, int(nv * fine / b * 3) + 4)), 1.3), 1, order=1); r = nd.map_coordinates(r, np.meshgrid(np.linspace(0, r.shape[0] - 1, nu), np.linspace(0, r.shape[1] - 1, nv), indexing="ij"), order=2); return (r - r.mean()) / r.std()
    Ss = nd.gaussian_filter(S, (5, 2.5)); wl = nd.gaussian_filter1d(nd.maximum_filter1d(wallz, 5), 3); xs = X[:, 0]; zs = Z[0]; iw = np.clip(np.round((wallz + .5 - zs[0]) / G).astype(int), 0, len(zs) - 1); brow = np.clip(np.minimum(T[np.arange(len(xs)), iw], land[np.arange(len(xs)), iw] + .1), bl, bh); brow = nd.gaussian_filter1d(nd.maximum_filter1d(brow, 5), 3)
    cu, cv = u[::8], v[::8]; ray = np.arange(-4.4, place.get('reach', 12.0) + .4, .1); p = home + e1 * cu[:, None, None, None] + e2 * cv[None, :, None, None] + out * ray[None, None, :, None]; i = np.clip((p[..., 0] - xs[0]) / G, 0, len(xs) - 1); k = np.clip((p[..., 2] - zs[0]) / G, 0, len(zs) - 1); top = nd.map_coordinates(Ss, [i, k], order=1); wz = np.interp(p[..., 0], xs, wl); by = np.interp(p[..., 0], xs, brow); by = by - out[1] / out[2] * np.maximum(0, wz - p[..., 2]) if 'up' in place else by; must = (p[..., 2] < wz + place.get('lip', 1.0)) & (p[..., 1] < by + .05); hull = (p[..., 1] < np.minimum(top, by + .35)) & (p[..., 2] > wz); first = lambda b: np.where(b.all(2), place.get('reach', 12.0) + .3, ray[np.argmin(b, 2)])
    F, W = first(must | hull | ((p[..., 2] < wz) & (p[..., 1] < by + .05))), first(must | ((p[..., 2] < wz) & (p[..., 1] < by + .05))); foot = home[1] + e1[1] * U + e2[1] * V; F = nd.gaussian_filter1d(F, 4, axis=0); wx = home[0] + e1[0] * cu[:, None] + e2[0] * cv + out[0] * F; wy = home[1] + e1[1] * cu[:, None] + e2[1] * cv + out[1] * F; bump = lambda c, w, q: np.exp(-np.abs((wx - c) / w) ** q); down = np.clip((9.5 - wy) / 4.5, 0, 1); F = F + sum((k + kd * down ** 1.5) * bump(cx + lean * (wy - 7), w, q) * (np.clip((10.2 - wy) / .7, .1, 1) if top_ else 1) for cx, lean, w, q, k, kd, top_ in place['ribs']); F = F - sum(k * step(wy - y - .10 * (wx - cx), .3) * bump(cx, w, 6) for cx, w, y, k in place.get('ledges', [])); F = np.minimum(F, (np.interp(wx, *np.array(place['front'], float).T) - 3.3 / nigh(place, wx) - (home[2] + e1[2] * cu[:, None] + e2[2] * cv)) / out[2]) if isinstance(place.get('front'), (list, tuple)) else F; F = np.maximum(F, W); up = lambda a: nd.zoom(a, (nu / a.shape[0], nv / a.shape[1]), order=1, grid_mode=True, mode="nearest"); Wf = up(W)
    grown = num('GROWN', 1); lev = [-5.0]
    while lev[-1] < high - .2: lev.append(lev[-1] + float(np.clip(g.lognormal(-.35, .5), .3, 1.7)))
    if grown: gb = np.random.default_rng(1407); c_ = -60 + np.cumsum(np.clip(gb.lognormal(-.1, .6, 400), .3, 2.6)); c_ = (c_ - b @ home - bed @ np.array([0, place.get('up', 0.0), 0]) - bed @ np.array([place.get('at', (0, 0))[0], 0, place.get('at', (0, 0))[1]])) / (b @ e2); lev = [-5.0] + thick([float(a) for a in c_ if -4.8 < a < high - .2])
    n = len(lev); big = []; at = u[0] + 1
    while at < u[-1]: big.append(at); at += float(np.clip(g.lognormal(.75, .5), .9, 5.0)) * num('APART', 1)
    shift = np.zeros(nu); joints = []
    for q in big: lo = g.uniform(-5.5, 1.5); joints.append(dict(u=q, lean=g.normal(.2, .10), lo=lo if g.random() < .5 else -6, hi=lo + g.uniform(2.0, 6.5) if g.random() < .6 else high + .8, throw=g.normal(0, .30), decay=g.uniform(.8, 3.2), open=g.random() < .7, big=True)); shift += g.normal(0, .07) * step(u - q, .05)
    L = np.array([l + .16 * wave(0, 2.2) * min(1, .5 + .2 * k) * .6 + .035 * num('SOFT', .15) * wave(0, .35) + shift for k, l in enumerate(lev)]); L = np.maximum.accumulate(L + np.arange(n)[:, None] * 1e-3, 0)
    mids = np.array([[np.interp(np.clip((L[k, ::8] + L[min(k + 1, n - 1), ::8]) / 2, cv[0], cv[-1])[a], cv, F[a]) for a in range(len(cu))] for k in range(n)]); drop = np.maximum(0, mids[:-1] - mids[1:]); act = np.array([np.clip(.35 + .75 * wave(0, num('LEDGE', 5.0) if grown else 1.8)[::8], .0, 1.4) for _ in range(n - 1)]) ** 2.6 + .01; gap = np.abs(np.subtract.outer(np.array(lev[1:]), np.array(lev[1:]))); ker = np.exp(-(gap / 1.0) ** 2)
    share = np.einsum("ij,ja->ija", ker, act); share /= share.sum(1, keepdims=True); move = np.einsum("ia,ija->ja", drop, share); foot0 = mids[0]; H = np.repeat(np.repeat(foot0[:, None], 8, 0)[:nu], nv, 1); H = np.interp(np.arange(nu), np.arange(len(cu)) * 8, foot0)[:, None] * np.ones(nv)
    weather = cloud(3.0, 2.2); weather = np.clip(.5 + .33 * weather, 0, 1)
    for k in range(n - 1): a = np.interp(np.arange(nu), np.arange(len(cu)) * 8, move[k])[:, None]; d = V - L[k + 1][:, None]; H -= a * (.9 * step(d, fine) + .10 * step(d + .5 * (lev[k + 1] - lev[k]), lev[k + 1] - lev[k] + .3))
    at = ul + 1 + g.uniform(0, 2); tall = []
    while at < ur - 2: tall.append(dict(u=at, lean=g.normal(.12, .07), lo=-6, hi=high + .8, throw=g.choice([-1, 1]) * g.uniform(.1, .5), decay=g.uniform(1.2, 4.0), open=True, big=True, gully=g.random() < .4)); at += float(np.clip(g.lognormal(1.0, .5), 1.3, 6.5)) * num('APART', 1)
    joints += tall
    for q in list(joints):
        if g.random() < .8 * num('PAIRS', 1): joints.append(dict(u=q["u"] + g.uniform(.4 + .5 * grown, 1.6 + .6 * grown), lean=q["lean"] + g.normal(0, .05), lo=(a := g.uniform(-5, 5)), hi=a + g.uniform(.7, 2.4), throw=g.normal(0, .12), decay=g.uniform(.4, 1.5), open=g.random() < .5, big=False))
    for q in range(round(9 * wide_ * num('PAIRS', 1))): joints.append(dict(u=g.uniform(ul + .5, ur - 2), lean=-g.uniform(.5, .95), lo=(a := g.uniform(-4, 4)), hi=a + g.uniform(1.2, 3.6), throw=g.normal(0, .24), decay=g.uniform(.6, 2.0), open=g.random() < .5, big=True))
    snap = lambda y, x: L[np.argmin(np.abs(L[:, int(np.clip((x - u[0]) / fine, 0, nu - 1))] - y)), int(np.clip((x - u[0]) / fine, 0, nu - 1))]
    H0 = H.copy(); joints = joints if rough else []
    if grown:
        for q in joints: two = q['lean'] < -.3; q['lean'] = (-.62 if two else .17) + g.normal(0, .035); q['wide'] = 1.7
    for q in joints:
        jag = sum(step(v - g.uniform(-5, 7), .06) * g.normal(0, .07) for _ in range(9)); Lq = L[:, int(np.clip((q['u'] - u[0]) / fine, 0, nu - 1))]; jag = jag + sum(step(v - y, .05) * g.normal(0, .17) * (num('JOG', 1) if q.get('big') else 1) for y in Lq) if grown else jag; gape = np.clip(g.lognormal(-.25, .8, len(Lq) + 1), 0, 2.4)[np.searchsorted(Lq, v)] if grown else 1.0; gape = np.where(gape < .45, 0, gape) if grown else gape; pu = q["u"] + q["lean"] * v + .06 * wave(1, .8) + .012 * wave(1, .12) + jag; lo, hi = snap(q["lo"], q["u"]), snap(q["hi"], q["u"]); hi = hi if hi > lo + .3 else lo + .8; ins = step(v - lo, .05) * step(hi - v, .05); q["line"], q["ins"] = pu, ins; d = U - pu; th = q["throw"] * (1 + .35 * wave(1, .9)) * ins; sg = g.choice([-1, 1]); H += th * step(d * sg, fine) * np.exp(-np.maximum(0, d * sg) / q["decay"]) if q["throw"] else 0
        if q["open"]: w = np.clip((.30 if q.get("gully") else .055 * q.get('wide', 1) if q["big"] else .035 * q.get('wide', 1)) * (1 + .75 * wave(1, .45) * (.4 if q.get("gully") else 1)) * gape, 0, .5) * ins; dep = np.clip(.38 + .22 * wave(1, .6), .06, .95) * (1.25 if q.get("gully") else 1 if q["big"] else .55); H -= np.where(w > .012, dep * np.clip(1.25 - np.abs(d) / np.maximum(w, .012), 0, 1), 0)
    for k in range(1, n if rough else 1):
        for c in range(round(g.integers(3, 7) * wide_)): a = g.uniform(ul + .5, ur - 2); long = g.uniform(.5, 3.2); h = g.uniform(.05, .26); e = g.uniform(.08, .42); r = np.clip(1.15 - np.abs(u - a) / long * 1.2 + .3 * wave(0, .25), 0, 1); d = L[k][:, None] - V; H -= np.where(d > 0, (e * r)[:, None] * np.clip(1.1 - d / (h * (.4 + r))[:, None], 0, 1), 0)
    for _ in range(round(110 * wide_ * num('PAIRS', 1)) if rough else 0): a, b = g.uniform(ul + .5, ur - 2), g.uniform(-4.8, high - .4); long = g.lognormal(.1, .5); t = np.clip(1.2 - np.abs(u - a) / long * 1.3, 0, 1) * g.choice([1, 1, -1]) * g.uniform(.025, .15); f = b + .05 * wave(0, .7) + g.normal(0, .03) * (u - a); d = V - f[:, None]; H -= t[:, None] * step(d, fine) * np.exp(-np.maximum(0, d) / g.uniform(.25, .9))
    lost = 0; gone = []; clouds = [cloud(.9, .7) for _ in range(3)]
    for _ in range(round(num("LOST", 230) * wide_) if rough else 0):
        q = joints[g.integers(len(joints))]; k = g.integers(1, n); y0 = g.uniform(-4.5, high - .7); y0 = L[k, int(np.clip((q["u"] - u[0]) / fine, 0, nu - 1))]; iv = int(np.clip((y0 - v[0]) / fine, 0, nv - 1)); a0 = q["line"][iv]; ia = int(np.clip((a0 - u[0]) / fine, 0, nu - 1))
        if g.random() > .15 + weather[ia, iv] ** 1.5 or not ul + .5 < a0 < ur - 2: continue
        wide = float(np.clip(g.lognormal(-.6 + .5 * grown + num('GREAT', 0), .6), .15, 2.6 + 2 * num('GREAT', 0))); tall = float(np.clip(g.lognormal(-.9, .5), .12, 1.1)); tall = float(L[min(k + 1, n - 1), ia] - L[k, ia]) * g.choice([1, .5]) if grown else tall; tall = float(np.clip(tall, .2, 2.0)); sg, su = g.choice([-1, 1]), g.choice([-1, 1], p=[.35, .65]); du = (U - q["line"]) * sg; dv = (V - L[k][:, None]) * su; dep = float(np.clip(g.lognormal(-1.7 + .7 * grown, .55), .05, .9)); edge = 1 - du / wide - dv / tall * g.uniform(0, .7) + .10 * clouds[g.integers(3)]; ins = (du > 0) & (dv > 0) & (dv < tall) & (edge > 0); H -= np.where(ins, dep * np.clip(edge * g.uniform(1.2, 5) * (1 + 6 * num('GREAT', 0)), 0, 1), 0); lost += 1; gone.append((a0 + sg * wide / 2, float(L[k, ia] + su * tall / 2), wide, tall, dep))
    uv = np.c_[U.ravel(), V.ravel()]
    def scallop(gap, amp, squash):
        nn = int((ur - ul) * (high + 5.6) / gap ** 2 * squash); c = np.c_[g.uniform(u[0], u[-1], nn), g.uniform(v[0], v[-1], nn)]; sc = np.array([1, squash]); off = g.uniform(0, .5, nn) * gap ** 2 * .35; tl = g.normal(0, .16 * gap, (nn, 2)); ds, ix = cKDTree(c * sc).query(uv * sc, 5, workers=4); r = off[ix] + ds ** 2 * .5 + ((uv[:, None] - c[ix]) * tl[ix]).sum(2); r = r.min(1).reshape(nu, nv); return (r - r.mean()) / r.std() * amp
    def cells(gap, amp, tilt, slot, gate):
        warp = [.16 * gap * cloud(gap * 1.6, gap * 1.6) for _ in range(2)]; q = np.c_[(U - .2 * V + warp[0]).ravel() / 1.0, (V + warp[1]).ravel() * 1.5]; nn = int((ur - ul) * (high + 5.6) * 1.5 / gap ** 2); c = np.c_[g.uniform(u[0] - 2, u[-1] + 2, nn), g.uniform(v[0], v[-1], nn) * 1.5]; ds, ix = cKDTree(c).query(q, 2, p=np.inf, workers=4); off = np.clip(g.normal(0, 1, nn), -2.2, 1.6); tl = g.normal(0, tilt, (nn, 2)); r = (off[ix[:, 0]] * amp + ((q - c[ix[:, 0]]) * tl[ix[:, 0]]).sum(1)).reshape(nu, nv); f = (ds[:, 1] - ds[:, 0]).reshape(nu, nv); return r * gate - slot * gap * np.clip(1.2 - f / .05, 0, 1) * np.clip(cloud(.9, .7) - .5, 0, 1)
    soft_ = num('SOFT', .15); lean_ = num('LEAN', 1.6)
    if rough: H += cells(.95, num("CELL", .09), .10 * lean_, .16, .45 + .75 * weather) + cells(.42, num("CHIP", .045), .10 * lean_, .10, 1.9 * np.clip(.35 + .6 * cloud(1.3, .9), 0, 1) ** 2)
    calm = np.clip(.65 + .45 * cloud(1.6, 1.2), .25, 1.5); H += scallop(1.3, num("SCOOP", .03) * soft_, 1.5) * calm + scallop(.5, .012, 1.6) * np.clip(calm * 1.3 - .3, .2, 1.4) * soft_ + soft_ * (.05 * cloud(2.4, 1.8) + .012 * cloud(.35, .22))
    H = H if rough else nd.gaussian_filter(H, 3)
    M = np.zeros_like(H); px = home[0] + e1[0] * U + e2[0] * V + out[0] * H0; py = foot + out[1] * H0
    for cx, cy, w, h in place['calm'] if rough else []:
        i0, k0 = np.unravel_index(np.argmin((px - cx) ** 2 + (py - cy) ** 2), H.shape); du = U - u[i0] - .16 * (V - v[k0]) + .035 * cloud(.8, .6); dv = V - v[k0] + .03 * cloud(1.0, .5) - g.normal(0, .04) * (U - u[i0]); a, b = du / (w / 2), dv / (h / 2); cut = g.choice([-1, 1], 2); m_ = (np.abs(a) < 1) & (np.abs(b) < 1) & (cut[0] * a * .9 + cut[1] * b < 1.25); level = np.percentile(H0[m_], 62) + .05; f = level + (du * g.normal(0, .05) + dv * g.normal(-.10, .04)) - .07 * (a ** 2 + .6 * b ** 2) + .02 * cloud(1.6, 1.2)
        for _ in range(4): e_ = unit([g.normal(0, .5), 1]) if g.random() < .6 else unit([1, g.normal(0, .4)]); f = f - g.uniform(.02, .06) * step(a * e_[0] + b * e_[1] - g.uniform(.1, .8) * g.choice([-1, 1]) + .10 * cloud(.6, .5), .02)
        H = np.where(m_, f, H); M = np.maximum(M, m_)
    rel = H - H0; rel = np.clip(rel - nd.uniform_filter(rel, int(1.3 / fine)), -.35, .35) * (1 - M); H = np.maximum(H, Wf + num('SHOULDER', .7) + rel); H = np.minimum(H, up(F) + 1.3 + (foot < 5) * .5); xx = home[0] + e1[0] * U + e2[0] * V + out[0] * H; low = np.clip((foot + out[1] * H - np.interp(xx, [place['foot'][0][0], place['foot'][1][0]], [place['foot'][0][1], place['foot'][1][1]])) / .8, 0, 1); H = H * low + nd.gaussian_filter(H, 14) * (1 - low)
    x = home[0] + e1[0] * U + e2[0] * V + out[0] * H; fall = place["fall"]; near = np.exp(-((x - fall) / 1.5) ** 4); a = foot + out[1] * H; scar = near * step(a - 5.2, .6) * step(8.6 + .12 * (x - fall) * 2 - a, .05); H -= scar * (.55 + .22 * (a - 6.5) * .5 + .10 * clouds[0] * .5) * (H > Wf + .3); H = np.maximum(H, Wf + num('SHOULDER', .7) + rel * low)
    if isinstance(place.get('front'), (list, tuple)): xn = home[0] + e1[0] * U + e2[0] * V + out[0] * H; lim = (np.interp(xn, *np.array(place['front'], float).T) - 3.0 / nigh(place, xn) - (home[2] + e1[2] * U + e2[2] * V)) / out[2] + .3 * nd.gaussian_filter(clouds[1], 6); fine_ = H - nd.gaussian_filter(H, 12); H = np.where(H > lim, lim + np.minimum(.12 * (H - lim), .35) + np.clip(.7 * fine_, -.3, .3), H); print('held behind the front', round(float((H > lim).mean()), 3))
    k = int(.6 / fine); up2 = nd.maximum_filter1d(H, k + 1, axis=1, origin=-(k // 2)); deep = up2 - H; H = np.maximum(H, up2 - num('JUT', .3)); print('overhang filled', round(float((deep > .3).mean()), 3), 'deepest before', round(float(deep[(foot > 5) & (foot < 9)].max()), 2))
    if grown and rough:
        ease = np.clip(.75 + .35 * cloud(2.2, 1.6), .3, 1.2)
        for _ in range(int(num('ROUND', 3))): H = H - ease * .8 * np.maximum(0, H - nd.gaussian_filter(H, 2.2))
        n1, n2 = cloud(1.1, .8), cloud(.5, .36); gate = np.clip(.7 + .4 * cloud(2.0, 1.5), .25, 1.5); H = H + num('KNOB', 1) * gate * (.04 * n1 + .02 * n2) * low; H = np.maximum(H, Wf + .3)
    if place.get("after") and os.path.exists(name := FIELD % place["after"]):
        q = np.load(name); shift3 = np.linalg.solve(np.c_[e1, e2, out], home - q["home"] + np.array([0, place.get("up", 0.0) - (float(q["up"]) if "up" in q.files else place.get("up", 0.0)), 0])); a = U + shift3[0]; b = V + shift3[1]; H2 = nd.map_coordinates(q["H"].astype(float), [(a - q["u0"]) / fine, (b - q["v0"]) / fine], order=1, mode="nearest") - shift3[2]; at = place["seam"]; d = (home[0] + e1[0] * U + e2[0] * V + out[0] * (H + H2) / 2 - at) * (1 if at < mid else -1); t = np.clip((d - .7 - .35 * cloud(.9, .5) - .25 * step(np.sin(V * 2.3 + 1.1), .1)) / .9, 0, 1); print("join", place["after"], "gap at the seam", round(float(np.abs(H - H2)[np.abs(d) < .1].mean()), 2)); H = H2 + (H - H2) * t * t * (3 - 2 * t)
    np.savez(FIELD % place["name"], up=place.get("up", 0.0), H=H.astype(np.float32), home=home, e1=e1, e2=e2, out=out, u0=u[0], v0=v[0])
    spot = []
    for a, b, w, h, d in gone: h0 = H[int(np.clip((a - u[0]) / fine, 0, nu - 1)), int(np.clip((b - v[0]) / fine, 0, nv - 1))]; q = home + e1 * a + e2 * b + out * h0; spot.append((float(q[0]), float(q[1]), w, h, d))
    print("field", round(time.time() - t0, 1), "beds", n, "joints", len(joints), "lost", lost); D = np.zeros((nu // 2, nv // 2, len(s)), np.float32)
    for a in (0, 1):
        for b in (0, 1): D += np.clip((H[a::2, b::2, None] - s) / vox + .5, 0, 1).astype(np.float32) * .25
    if rough:
        def lump(gap): k = vox * 2.6 / gap; w = g.normal(size=tuple(int(n * k) + 4 for n in D.shape)); w = nd.gaussian_filter(w, .9); w = (w / w.std()).astype(np.float32); return lambda n: nd.map_coordinates(w, n * np.float32(k) + 1, order=1, output=np.float32)
        fs = [(lump(.7), lump(.28)) for _ in range(2)]; amp = num("SIDE", 0) / vox
        src = D.copy()
        for a in range(0, D.shape[0], 48): n = np.stack(np.meshgrid(np.arange(a, min(a + 48, D.shape[0])), np.arange(D.shape[1]), np.arange(D.shape[2]), indexing="ij")).astype(np.float32); n[0] += amp * (np.clip(fs[0][0](n), -1.6, 1.6) + .5 * fs[0][1](n)); n[1] += .5 * amp * (np.clip(fs[1][0](n), -1.6, 1.6) + .5 * fs[1][1](n)); D[a:a + 48] = nd.map_coordinates(src, n, order=1, output=np.float32, mode="nearest")
    y = foot[::2, ::2]; D[:, :3] = 0; D[:, -3:] = 0; D[:3] = 0; D[-3:] = 0; D[:, :, :3] = 0; D[:, :, -3:] = 0; soft = nd.gaussian_filter(D, .5, truncate=3); wide = nd.uniform_filter(nd.uniform_filter(D, 5), 5); sh = D.shape; small = nd.gaussian_filter(g.normal(size=tuple(k // 5 + 3 for k in sh)), 1.0); small = small / small.std(); knock = nd.zoom(small.astype(np.float32), [a / b for a, b in zip(sh, small.shape)], order=1); knock = np.clip(knock * .8 + .35, 0, 1.9) * num("WEAR", .1); A = soft - knock * np.maximum(0, .47 - wide); A = weathered(D, g, vox, (-e1[1], -e2[1], -out[1])) if grown and rough else A; A[:2] = 0; A[-2:] = 0; A[:, :2] = 0; A[:, -2:] = 0; A[:, :, :2] = 0; A[:, :, -2:] = 0
    o = home + e1 * (u[0] + fine / 2) + e2 * (v[0] + fine / 2) + out * s[0]; mass, said = surface(A, np.c_[e1 * vox, e2 * vox, out * vox, o], int(num("TRI", place["tri"]))); print("worn", said, round(time.time() - t0, 1)); return mass, spot, fall
