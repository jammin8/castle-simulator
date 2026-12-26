import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree
from cast import *

ATLAS, DENSITY = 4096, 760.0
MAT = {n: i for i, n in enumerate("skin eye hair wool linen leather fur steel mail wood bone string iron brass cloth quilt".split())}
TINT = {n: i for i, n in enumerate("none skin hair clothA clothB clothC leather metal device".split())}
R2 = 0.70710678
BODYSET = np.load(HOME + "/work/body.npz")
MEN = BODYSET["men"]; BW = BODYSET["weights"]; BF = BODYSET["faces"]


def unit(v): return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)
def rot(axis, a):
    x, y, z = np.array(axis, float) / np.linalg.norm(axis); c, s = np.cos(a), np.sin(a); k = 1 - c
    return np.array([[c + x*x*k, x*y*k - z*s, x*z*k + y*s], [y*x*k + z*s, c + y*y*k, y*z*k - x*s], [z*x*k - y*s, z*y*k + x*s, c + z*z*k]])
def smooth(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1); return t * t * (3 - 2 * t)


class Mesh:
    def __init__(s, P, F, UV=None, N=None, mat="steel", tint="none", wear=0.0, ao=1.0, thin=0.0, J=None, W=None, loose=0, crease=42):
        s.P = np.asarray(P, float).reshape(-1, 3); s.F = np.asarray(F, int).reshape(-1, 3)
        n = len(s.P)
        s.UV = np.zeros((n, 2)) if UV is None else np.asarray(UV, float).reshape(-1, 2)
        full = lambda x: np.broadcast_to(np.asarray(x, float), (n,)).copy()
        s.wear, s.ao, s.thin, s.loose = full(wear), full(ao), full(thin), full(loose)
        s.mat = np.full(n, MAT[mat]); s.tint = np.full(n, TINT[tint])
        s.J = np.zeros((n, 4), int) if J is None else J; s.W = np.tile([1., 0, 0, 0], (n, 1)) if W is None else W
        s.at = np.zeros(n)
        s.N = N
        if N is None: s.split(crease)
    KEYS = ("P", "UV", "wear", "ao", "thin", "loose", "mat", "tint", "J", "W", "at", "N")
    def pick(s, i):
        m = object.__new__(Mesh)
        for k in Mesh.KEYS: setattr(m, k, getattr(s, k)[i].copy())
        return m
    def copy(s):
        m = s.pick(np.arange(len(s.P))); m.F = s.F.copy(); return m
    def split(s, crease):
        F = s.F; a = np.cross(s.P[F[:, 1]] - s.P[F[:, 0]], s.P[F[:, 2]] - s.P[F[:, 0]])
        good = np.linalg.norm(a, axis=1) > 1e-13; F = F[good]; a = a[good]; u = unit(a)
        key = np.unique(np.round(s.P * 2e5).astype(np.int64), axis=0, return_inverse=True)[1].ravel()
        by = [[] for _ in range(key.max() + 1)]; big = [[] for _ in range(key.max() + 1)]; X = s.P[F]; ang = np.stack([np.arccos(np.clip((unit(X[:, (c + 1) % 3] - X[:, c]) * unit(X[:, (c + 2) % 3] - X[:, c])).sum(1), -1, 1)) for c in range(3)], 1)
        for t, f in enumerate(F):
            for c in range(3): by[key[f[c]]].append(t); big[key[f[c]]].append(ang[t, c])
        by = [np.array(x, int) for x in by]; big = [np.array(x) for x in big]
        cosc = np.cos(np.radians(crease)); seen = {}; idx = []; nor = []; out = np.zeros_like(F)
        for t, f in enumerate(F):
            for c, v in enumerate(f):
                near = by[key[v]]; m = u[near] @ u[t] > cosc; n = (u[near][m] * big[key[v]][m][:, None]).sum(0); n /= max(np.linalg.norm(n), 1e-12)
                k = (v, *np.round(n * 24).astype(int))
                if k not in seen: seen[k] = len(idx); idx.append(v); nor.append(n)
                out[t, c] = seen[k]
        keep = np.array(idx, int)
        s.N = np.zeros((len(s.P), 3))
        m = s.pick(keep); m.N = np.array(nor).reshape(-1, 3)
        for k in Mesh.KEYS: setattr(s, k, getattr(m, k))
        s.F = out
    def move(s, M=None, t=(0, 0, 0)):
        if M is not None:
            s.P = s.P @ np.asarray(M).T; s.N = unit(s.N @ np.linalg.inv(np.asarray(M)))
            if np.linalg.det(M) < 0: s.F = s.F[:, ::-1]
        s.P = s.P + np.asarray(t); return s
    def bind(s, joint):
        s.J = np.zeros((len(s.P), 4), int); s.J[:, 0] = joint; s.W = np.tile([1., 0, 0, 0], (len(s.P), 1)); return s
    def skin(s, allow=None, soft=.025):
        s.J, s.W = weigh(s.P, allow, soft); return s
    def set(s, **k):
        for n, v in k.items():
            if n == "mat": s.mat[:] = MAT[v]
            elif n == "tint": s.tint[:] = TINT[v]
            else: getattr(s, n)[:] = v
        return s


def join(parts):
    parts = [p for p in parts if p is not None and len(p.F)]
    m = object.__new__(Mesh); at = 0; F = []
    for p in parts: F.append(p.F + at); at += len(p.P)
    for k in Mesh.KEYS: setattr(m, k, np.concatenate([getattr(p, k) for p in parts]))
    m.F = np.concatenate(F); return m


def near(P, Q, k):
    k = min(k, len(Q)); t = KDTree(len(Q))
    for i, q in enumerate(Q.tolist()): t.insert(q, i)
    t.balance(); I = np.zeros((len(P), k), int); D = np.zeros((len(P), k))
    for i, p in enumerate(P.tolist()):
        r = t.find_n(p, k); I[i] = [x[1] for x in r]; D[i] = [x[2] for x in r]
    return I, D


BV = base_body()
GROUP = np.argmax(BW, 1)
def pool(allow):
    b = BV if allow is None else BV[np.isin(GROUP[BV], allow)]
    return b[::2] if len(b) > 6000 else b

def weigh(P, allow=None, soft=.025, table=None):
    b = pool(allow); I, D = near(P, MEN[b], 24)
    w = np.exp(-((D - D.min(1, keepdims=True)) / soft) ** 2); w /= w.sum(1, keepdims=True)
    A = (BW[b][I] * w[..., None]).sum(1)
    if allow is not None:
        m = np.zeros(24); m[allow] = 1; A = A * m
    if table is not None: A = table(P, A)
    J = np.argsort(-A, 1)[:, :4]; W = np.take_along_axis(A, J, 1); W[W < .02] = 0
    return J, W / np.maximum(W.sum(1, keepdims=True), 1e-9)


def warp(P, people, allow=None, soft=.05, k=32):
    if people == "men": return P.copy()
    b = pool(allow); I, D = near(P, MEN[b], k)
    w = np.exp(-((D - D.min(1, keepdims=True)) / soft) ** 2); w /= w.sum(1, keepdims=True)
    M, T = MEN[b][I], BODYSET[people][b][I]
    c = (M * w[..., None]).sum(1); t = (T * w[..., None]).sum(1)
    size = {"orcs": 1.12, "goblins": .78, "clans": 1.02, "elves": .99, "dwarves": 1.05}[people]
    return t + (P - c) * size


def tri(nv, nu, wrap, flip=False):
    F = []
    for j in range(nv - 1):
        for i in range(nu - (0 if wrap else 1)):
            a, b = j * (nu + 1) + i if wrap else j * nu + i, j * (nu + 1) + i + 1 if wrap else j * nu + i + 1
            c, d = a + (nu + 1 if wrap else nu), b + (nu + 1 if wrap else nu)
            F += [(a, c, b), (b, c, d)] if (i + j) % 2 else [(a, c, d), (a, d, b)]
    F = np.array(F)
    return F[:, ::-1] if flip else F


def cubic(A, x, axis, wrap):
    n = A.shape[axis]; i = np.floor(x).astype(int); f = x - i; A = np.moveaxis(A, axis, 0)
    g = (lambda k: A[k % n]) if wrap else (lambda k: A[np.clip(k, 0, n - 1)])
    f = f.reshape(-1, *[1] * (A.ndim - 1)); a, b, c, d = g(i - 1), g(i), g(i + 1), g(i + 2)
    r = b + .5 * f * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)))
    return np.moveaxis(r, 0, axis)

def resample(Q, v, u, wrap):
    return cubic(cubic(Q, np.asarray(v) * (Q.shape[0] - 1), 0, False), np.asarray(u) * (Q.shape[1] if wrap else Q.shape[1] - 1), 1, wrap)

def relax(Q, su, sv, wrap):
    def g(A, s, axis, wrap):
        if s <= 0: return A
        r = int(np.ceil(s * 2.5)); k = np.exp(-.5 * (np.arange(-r, r + 1) / s) ** 2); k /= k.sum(); B = np.moveaxis(A, axis, 0); n = len(B)
        if wrap: o = sum(w * np.roll(B, -d, 0) for w, d in zip(k, range(-r, r + 1)))
        else:
            def ref(i):
                lo = i < 0; hi = i > n - 1; c = np.clip(np.where(lo, -i, np.where(hi, 2 * (n - 1) - i, i)), 0, n - 1)
                x = B[c]; sh = (slice(None),) + (None,) * (B.ndim - 1)
                return np.where(lo[sh], 2 * B[:1] - x, np.where(hi[sh], 2 * B[-1:] - x, x))
            o = sum(w * ref(np.arange(n) + d) for w, d in zip(k, range(-r, r + 1)))
        return np.moveaxis(o, 0, axis)
    return g(g(Q, su, 1, wrap), sv, 0, False)

def gridnormal(Q, wrap):
    if wrap: du = np.roll(Q, -1, 1) - np.roll(Q, 1, 1)
    else: du = np.gradient(Q, axis=1)
    return unit(np.cross(np.gradient(Q, axis=0), du))


class Sheet:
    LEVELS = [(1, 1), (.5, .5), (.27, .27)]
    def __init__(s, Q, wrap, rect, nu, nv, mat, tint, hem=(False, True), allow=None, thick=.006, thin=.0, loose=0, rows=None, out=1, table=None, ao=1.0, bias=1):
        s.bias = bias
        s.Q, s.wrap, s.rect, s.nu, s.nv = Q, wrap, rect, nu, nv
        s.mat, s.tint, s.hem, s.allow, s.thick, s.thin, s.loose, s.rows, s.out, s.table, s.ao = mat, tint, hem, allow, thick, thin, loose, rows, out, table, ao
    def level(s, k):
        f = [(1, 1), (.5, .46), (.46, .40) if s.nu >= 40 else (.30, .26), (.16, .13), (.1, .08)][k]
        lo = [(3 if s.wrap else 2), 2]; nu = max(lo[0], round(s.nu * f[0])); nv = max(lo[1], round(s.nv * f[1]) + 1)
        NV, NU = s.Q.shape[:2]
        S = relax(s.Q, NU / nu * .22, NV / nv * .22, s.wrap)
        n = gridnormal(relax(s.Q, NU / s.nu * .5, NV / s.nv * .5, s.wrap), s.wrap) * s.out
        v = np.linspace(0, 1, nv) if s.rows is None or k > 1 else np.interp(np.linspace(0, 1, nv), np.linspace(0, 1, len(s.rows)), s.rows)
        v = v ** s.bias if k else v
        u = np.arange(nu + 1) / nu if s.wrap else np.linspace(0, 1, nu)
        P, N = resample(S, v, u, s.wrap), unit(resample(n, v, u, s.wrap)); a = relax(s.Q, 5, 5, s.wrap); valley = ((a - s.Q) * n).sum(-1, keepdims=True); crease = np.repeat(np.exp(-90 * np.clip(resample(relax(valley, 1, 1, s.wrap), v, u, s.wrap), 0, .03)), 1, 2)[..., 0]
        if s.wrap and nu < 14:
            c = P[:, :-1].mean(1, keepdims=True); P = c + (P - c) * min(1.18, 1 / np.cos(np.pi / nu) ** .75)
        vv = v; loose = np.broadcast_to(np.asarray(s.loose(v) if callable(s.loose) else s.loose, float), v.shape)
        wear = np.maximum(smooth(.965, 1, v) * s.hem[1], smooth(.035, 0, v) * s.hem[0]) * .8
        ao = np.ones(nv) * s.ao
        if k < (1 if getattr(s, "plain", False) else 2):
            for end, on in ((0, s.hem[0]), (-1, s.hem[1])):
                if not on: continue
                inn = unit(P[1] - P[0] if end == 0 else P[-2] - P[-1]); a = P[end] - N[end] * s.thick; b = a + inn * .035
                add = [b, a] if end == 0 else [a, b]
                P = np.concatenate([add, P] if end == 0 else [P, add]); m = unit(N[end] * .1 - inn); q = [-N[end], m] if end == 0 else [m, -N[end]]
                N = np.concatenate([q, N] if end == 0 else [N, q])
                pad = lambda A, x: np.concatenate([x, A] if end == 0 else [A, x])
                tall = np.linalg.norm(np.diff(s.Q, axis=0), axis=-1).sum(0).mean() + 1e-6; vv = pad(vv, [v[0] + .042 / tall, v[0] + .006 / tall] if end == 0 else [v[-1] - .006 / tall, v[-1] - .042 / tall]); loose = pad(loose, [loose[end]] * 2); wear = pad(wear, [.3, .9] if end == 0 else [.9, .3]); ao = pad(ao, [.25, .8] if end == 0 else [.8, .25])
        nr, nc = P.shape[:2]
        x, y, w, h = s.rect
        if x == 0 and y == 0 and k < 2: run = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(P, axis=0), axis=-1).mean(1))]); vv = run / h
        UV = np.stack(np.broadcast_arrays(x + w * (.004 + .992 * u)[None], y + h * (.004 + .992 * vv)[:, None]), -1)
        rep = lambda a: np.repeat(a[:, None], nc, 1).ravel()
        J, W = weigh(P.reshape(-1, 3), s.allow, table=s.table)
        m = Mesh(P, tri(nr, nc - 1 if s.wrap else nc, s.wrap, s.out < 0), UV, N.reshape(-1, 3), s.mat, s.tint, rep(wear), (rep(ao).reshape(nr, nc) * np.pad(crease, ((2 * (k < (1 if getattr(s, "plain", False) else 2) and bool(s.hem[0])), 2 * (k < (1 if getattr(s, "plain", False) else 2) and bool(s.hem[1]))), (0, 0)), mode="edge")).ravel(), s.thin, J, W, rep(loose)); m.at[:] = 0 if s.rect[0] == 0 and s.rect[1] == 0 else 1; return m


def warped(m, people, allow=None):
    if people == "men": return m.copy()
    o = m.copy(); o.P = warp(m.P, people, allow)
    e = .004; N = m.N
    o.N = unit(warp(m.P + N * e, people, allow) - o.P) if False else m.N.copy()
    return o


def headed(m, people):
    o = m.copy(); s = BUILDS[people][6]; o.P = (m.P - rest("men")[5]) * s + rest(people)[5]; return o


COARSE = [0]
def lathe(profile, n, mat="steel", tint="none", M=None, t=(0, 0, 0), wear=None, crease=42, squash=(1, 1), arc=(0, 2 * np.pi), uvscale=1.0, **k):
    n = (n, max(5, n * 2 // 3), max(4, n // 2))[COARSE[0]]; pr = np.array(profile, float); a = np.linspace(arc[0], arc[1], n + 1); s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(pr, axis=0), axis=1))])
    P = np.stack([pr[:, :1] * np.cos(a) * squash[0], pr[:, :1] * np.sin(a) * squash[1], np.repeat(pr[:, 1:2], n + 1, 1)], -1)
    r = max(pr[:, 0].max(), .01)
    UV = np.stack(np.broadcast_arrays(a[None] * r, s[:, None]), -1) * uvscale
    m = Mesh(P, tri(len(pr), n, True), UV, None, mat, tint, 0 if wear is None else np.repeat(np.broadcast_to(wear, (len(pr),)), n + 1), crease=crease, **k)
    return m.move(M, t)


def tube(points, radii, n=6, mat="leather", tint="none", flat=1.0, cap=True, up=(0, 0, 1), crease=42, wear=0, **k):
    C = np.array(points, float); r = np.broadcast_to(np.asarray(radii, float), (len(C),)); n = (n, max(3, n - 2), 3)[COARSE[0]]
    if COARSE[0] and len(C) > 5: i = np.round(np.linspace(0, len(C) - 1, max(4, (len(C) - 1) * 3 // (5 * COARSE[0]) + 1))).astype(int); C, r = C[i], r[i]
    T = unit(np.gradient(C, axis=0)); P = []; f = np.array(up, float)
    for i in range(len(C)):
        f = f - T[i] * (f @ T[i])
        if np.linalg.norm(f) < 1e-4: f = np.cross(T[i], [1, .3, .2])
        f = f / np.linalg.norm(f); g = np.cross(T[i], f); a = np.arange(n + 1) / n * 2 * np.pi + np.pi / n
        P.append(C[i] + r[i] * (np.cos(a)[:, None] * f * flat + np.sin(a)[:, None] * g))
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))]); P = np.array(P); UV = np.stack(np.broadcast_arrays(np.linspace(0, 2 * np.pi, n + 1)[None] * r.max(), s[:, None]), -1); F = [tri(len(C), n, True)]
    if cap:
        P = np.concatenate([P.reshape(-1, 3), C[:1], C[-1:]]); UV = np.concatenate([UV.reshape(-1, 2), [[0, 0], [0, s[-1]]]]); m = len(C) * (n + 1); b = (len(C) - 1) * (n + 1)
        F += [np.array([(m, i, i + 1) for i in range(n)]), np.array([(m + 1, b + i + 1, b + i) for i in range(n)])]
    return Mesh(P, np.concatenate(F), UV, None, mat, tint, wear, crease=crease, **k)


def slab(outline, thick, bevel, mat="wood", tint="none", dome=None, wear=1.0, crease=35, back=None, **k):
    O = np.array(outline, float); c = O.mean(0); n = len(O); inner = c + (O - c) * (1 - bevel / np.linalg.norm(O - c, axis=1, keepdims=True))
    z = (lambda p: np.zeros(len(p))) if dome is None else dome
    rings = [(inner, thick / 2), (O, thick / 2 - bevel), (O, -thick / 2 + bevel), (inner, -thick / 2)]
    P = [np.column_stack([p, z(p) + h]) for p, h in rings] + [[[*c, z(c[None])[0] + thick / 2]], [[*c, z(c[None])[0] - thick / 2]]]
    P = np.concatenate(P); F = []
    for r in range(3):
        for i in range(n): j = (i + 1) % n; a, b, e, d = r * n + i, r * n + j, (r + 1) * n + j, (r + 1) * n + i; F += [(a, d, e), (a, e, b)]
    for i in range(n): j = (i + 1) % n; F += [(4 * n, i, j), (4 * n + 1, 3 * n + j, 3 * n + i)]
    w = np.concatenate([np.full(n, .5), np.full(2 * n, wear), np.full(n, .3), [0, 0]])
    return Mesh(P, F, P[:, :2] - P[:, :2].min(0), None, mat, tint, w, crease=crease, **k)


def ball(c, r, mat="steel", n=6, half=False, up=(0, 0, 1), tint="none", squash=1.0, **k):
    e = np.linspace(np.pi / 2, 0 if half else -np.pi / 2, max(2, n // 2) + 1); m = lathe([(r * np.cos(a), r * np.sin(a) * squash) for a in e], n, mat, tint, crease=80, **k)
    return m.move(frame(up), c)


def frame(z, x=None):
    z = unit(np.array(z, float)); x = np.array([1., 0, 0]) if x is None else np.array(x, float)
    if abs(x @ z) > .95 * np.linalg.norm(x): x = np.array([0, 1., 0])
    x = unit(x - z * (x @ z)); return np.stack([x, np.cross(z, x), z], 1)


def facing(P, F, K=None):
    key = np.unique(np.round(P * 2e5).astype(np.int64), axis=0, return_inverse=True)[1].ravel() if K is None else K
    a = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]]); n = np.zeros((key.max() + 1, 3))
    for k in range(3): np.add.at(n, key[F[:, k]], a)
    return unit(n[key])


def pieces(m):
    key = np.unique(np.round(m.P * 5e4).astype(np.int64), axis=0, return_inverse=True)[1].ravel(); F = key[m.F]; g = np.arange(key.max() + 1)
    for _ in range(400):
        low = g[F].min(1); h = g.copy()
        for k in range(3): np.minimum.at(h, F[:, k], low)
        h = h[h]
        if (h == g).all(): break
        g = h
    return np.unique(g[F[:, 0]], return_inverse=True)[1]


def carve(m, k): F = m.F[k]; u, inv = np.unique(F, return_inverse=True); q = m.pick(u); q.F = inv.reshape(-1, 3); return q


def block(m):
    c = m.P.mean(0); w, V = np.linalg.eigh(np.cov((m.P - c).T) + np.eye(3) * 1e-12)
    if w[1] > .45 * w[2]: n = V[:, 0]; r = unit(np.cross([0, 1., 0], n)) if abs(n[1]) < .9 else unit(np.cross([0, 0, 1.], n)); V = np.stack([n, r, np.cross(n, r)], 1)
    d = (m.P - c) @ V; lo, hi = np.percentile(d, 3, 0), np.percentile(d, 97, 0); P, N, F = [], [], []
    for a in range(3):
        for s in (0, 1):
            b_, c_ = (a + 1) % 3, (a + 2) % 3; q = np.zeros((4, 3)); q[:, a] = (lo, hi)[s][a]; q[:, b_] = [lo[b_], hi[b_], hi[b_], lo[b_]]; q[:, c_] = [lo[c_], lo[c_], hi[c_], hi[c_]]; q = c + q @ V.T; n = V[:, a] * (2 * s - 1); i = len(P) * 4; P.append(q); N.append(np.tile(n, (4, 1)))
            F += [(i, i + 1, i + 2), (i, i + 2, i + 3)] if np.cross(q[1] - q[0], q[2] - q[0]) @ n > 0 else [(i, i + 2, i + 1), (i, i + 3, i + 2)]
    P, N = np.concatenate(P), np.concatenate(N); r = m.pick(near(P, m.P, 1)[0][:, 0]); r.P, r.N, r.F = P, N, np.array(F); return r


def faced(m):
    e = m.P[m.mat == MAT["eye"]]; c = e.mean(0); s = np.ptp(e[:, 0]) / .095
    def care(P): d = (P - c) / s; r = np.hypot(d[:, 0] / .062, (d[:, 1] + .022) / .070); return np.clip(1.25 - r, 0, 1) ** .7 * smooth(-.060, -.030, d[:, 2])
    return care


def decimate(m, count, care=None, spare=None):
    if len(m.F) <= count: return m.copy()
    if spare:
        c = pieces(m); n = np.bincount(c); hold = np.array([spare(m, c == i, n[i]) for i in range(len(n))])[c]
        if hold.all() or not hold.any(): return decimate(m, count, care)
        return join([carve(m, hold), decimate(carve(m, ~hold), max(count - hold.sum(), int((~hold).sum() * .32)), care)])
    if (m.mat == MAT["hair"]).all(): return thin(m, count)
    ratio = count / len(m.F); out = []; c = pieces(m); n = np.bincount(c); keep = np.ones(len(n), bool); size = np.array([np.linalg.norm(np.ptp(m.P[m.F[c == i]].reshape(-1, 3), 0)) for i in range(len(n))])
    brass = np.array([m.mat[m.F[c == i][0, 0]] == MAT["brass"] for i in range(len(n))])
    if len(n) > 1:
        for i in np.where((size < .10) & ((n * ratio < np.where(brass, 40, 11)) if ratio < .6 else (brass & (n <= 12))))[0]:
            keep[i] = False
            if size[i] > .035: q = carve(m, c == i); out.append(q if len(q.F) <= 12 else block(q))
        count = max(8, count - sum(len(q.F) for q in out))
    left = keep[c]
    if not left.any(): return join(out) if out else thin(m, count)
    x = np.array([m.P[m.F[c == i]][..., 0].min() > .005 for i in range(len(n))]) * 1 + np.array([m.P[m.F[c == i]][..., 0].max() < -.005 for i in range(len(n))]) * 2
    kind = (m.mat * 64 + m.tint * 2 + (m.at > .5))[m.F[:, 0]] * 4 + x[c]; kinds = np.unique(kind[left]); e = np.linalg.norm(np.cross(m.P[m.F[:, 1]] - m.P[m.F[:, 0]], m.P[m.F[:, 2]] - m.P[m.F[:, 0]]), axis=1); E = e[left].sum()
    for k in kinds: g = left & (kind == k); w = g.sum() / left.sum() * .6 + e[g].sum() / max(E, 1e-12) * .4; out.append(thin(carve(m, g), max(4, int(count * w)), care))
    return join(out)


def thin(m, count, care=None, flip=False):
    if len(m.F) <= count: return m.copy()
    held = None if care is None or (m.mat != MAT["skin"]).any() else care(m.P)
    me = bpy.data.meshes.new("d"); me.from_pydata(m.P.tolist(), [], m.F.tolist()); l = me.uv_layers.new(); idx = np.empty(len(me.loops), int); me.loops.foreach_get("vertex_index", idx)
    l.data.foreach_set("uv", m.UV[idx].ravel()); o = bpy.data.objects.new("d", me); bpy.context.scene.collection.objects.link(o)
    if held is not None:
        vg = o.vertex_groups.new(name="care")
        for q in range(21): vg.add(np.where(np.round(held * 20) == q)[0].tolist(), q / 20, "REPLACE")
    w = o.modifiers.new("w", "WELD"); w.merge_threshold = 1e-6
    d = o.modifiers.new("d", "DECIMATE"); d.ratio = count / len(m.F); d.use_collapse_triangulate = True
    if held is not None: d.vertex_group = "care"; d.vertex_group_factor = .5; d.invert_vertex_group = flip
    e = o.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh(); e.calc_loop_triangles()
    P = np.array([v.co[:] for v in e.vertices]); T = np.array([t.vertices[:] for t in e.loop_triangles]); L = np.array([t.loops[:] for t in e.loop_triangles]); U = np.array([x.uv[:] for x in e.uv_layers[0].data])
    bpy.data.objects.remove(o); bpy.data.meshes.remove(me)
    if not len(T): return m.copy()
    if held is not None and not flip:
        now = (care(P[T].mean(1)) > .5).sum() / len(T); was = (care(m.P[m.F].mean(1)) > .5).sum() / len(m.F)
        if now < was: return thin(m, count, care, True)
    near_ = np.sort(np.stack([np.linalg.norm(P[T[:, i]] - P[T[:, (i + 1) % 3]], axis=1) for i in range(3)], 1), 1); size = near_.mean() + 1e-6
    fn = unit(np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]])); C = T.ravel(); own = np.arange(len(C)) // 3; order = np.argsort(C, kind="stable"); cnt = np.bincount(C, minlength=len(P)); start = np.concatenate([[0], np.cumsum(cnt)[:-1]])
    reps = cnt[C]; who = np.repeat(np.arange(len(C)), reps); step = np.arange(len(who)) - np.repeat(np.cumsum(reps) - reps, reps); other = own[order[start[C][who] + step]]; ok = (fn[other] * fn[own[who]]).sum(1) > .35; n = np.zeros((len(C), 3)); np.add.at(n, who[ok], fn[other[ok]]); L_ = np.linalg.norm(n, axis=1, keepdims=True); n = np.where(L_ > 1e-6, n / np.maximum(L_, 1e-9), fn[own])
    I, D = near(P, m.P, 16); u = U[L.ravel()]; cand = I[C]; cost = D[C] / size + np.linalg.norm(m.UV[cand] - u[:, None], axis=-1) * .3 / size + 1.2 * (1 - (m.N[cand] * n[:, None]).sum(-1)); cost[~np.isfinite(cost)] = 1e9; b = np.take_along_axis(cand, cost.argmin(1)[:, None], 1)[:, 0]; old = m.N[b]; N2 = np.where((old * n).sum(1, keepdims=True) > .55, old, n)
    key = np.column_stack([C, np.round(u * 20000), np.round(N2 * 12)]).astype(np.int64); _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); idx, pos, uvs, nor, F2 = b[first], P[C[first]], u[first], N2[first], inv.reshape(-1, 3)
    r = m.pick(np.array(idx)); r.P, r.UV, r.N, r.F = np.array(pos), np.array(uvs), np.array(nor), F2
    return r


def bodypiece(v, mask, uv, mat="skin", tint="skin"):
    _, vt, faces, uvs, groups = base(); idx = {}; P, U, S, F = [], [], [], []
    for f, u, g in zip(faces, uvs, groups):
        if g != "body" or not mask(f): continue
        c = []
        for a, b in zip(f, u):
            if (a, b) not in idx: idx[(a, b)] = len(P); P.append(v[a]); U.append(vt[b]); S.append(a)
            c.append(idx[(a, b)])
        F.append((c[0], c[1], c[2]))
        if len(c) == 4: F.append((c[0], c[2], c[3]))
    P, U, S, F = np.array(P), np.array(U), np.array(S), np.array(F)
    n = np.zeros_like(P); a = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]]); q = np.zeros((len(v), 3))
    for k in range(3): np.add.at(q, S[F[:, k]], a)
    m = Mesh(P, F, uv(U), unit(q[S]), mat, tint)
    A = BW[S]; m.J = np.argsort(-A, 1)[:, :4]; m.W = np.take_along_axis(A, m.J, 1); m.W[m.W < .02] = 0; m.W /= m.W.sum(1, keepdims=True)
    m.at[:] = 1; m.src = S
    return m


def grip(v, people, side, curl=(62, 84, 46), thumb=(30, 34, 30)):
    d, _, raw = rig(); s = ".L" if side > 0 else ".R"; g = 1 if side > 0 else -1; at = lambda q, b, e="head": q[d["joints"][d["bones"][b][e]]].mean(0)
    q = v.copy(); axis = unit(at(v, "finger2-1" + s) - at(v, "finger5-1" + s)); hand = rest(people)[9 if g > 0 else 13]; out = unit(np.array([g * R2, -R2, 0])); palm = np.array([-g * R2, -R2, 0])
    order = lambda n, k: [f"finger{n}-{i}{s}" for i in range(k, 4)]
    def turn(q, bones, axis, a, pivot):
        w = np.zeros(len(v))
        for b in bones:
            for i, x in raw.get(b, []):
                if i < len(v): w[i] += x
        w = np.clip(w, 0, 1)[:, None]
        for j in {x for b in bones for e in ("head", "tail") for x in d["joints"][d["bones"][b][e]]}: w[j] = 1
        for b in bones[:1]:
            for j in d["joints"][d["bones"][b]["head"]]: w[j] = 1
        return q * (1 - w) + ((q - pivot) @ rot(axis, a).T + pivot) * w
    sense = np.sign(np.cross(axis, out) @ palm)
    for n in (2, 3, 4, 5):
        for k in (3, 2, 1):
            q = turn(q, order(n, k), axis, sense * np.radians(curl[k - 1] + (n - 2) * 2), at(q, f"finger{n}-{k}{s}"))
    tx = unit(at(v, "finger1-3" + s) - at(v, "finger1-1" + s)); ta = unit(np.cross(tx, palm))
    for k in (3, 2, 1):
        q = turn(q, order(1, k), ta if k == 1 else unit(ta + .35 * out), np.radians(thumb[k - 1]), at(q, f"finger1-{k}{s}"))
    hole = np.mean([at(q, f"finger{n}-2{s}") for n in (2, 3, 4)] + [at(q, f"finger{n}-3{s}", "tail") for n in (2, 3, 4)] + [at(q, f"finger{n}-1{s}") for n in (2, 3, 4)], 0)
    goal = rest(people)[23 if g > 0 else 22]; shift = goal - hole; shift[2] *= .3
    w = BW[:, 9 if g > 0 else 13][:, None]
    return q + w * shift, shift


def occlude(m, tree, reach=.22, rays=28, strength=.85):
    g = (np.arange(rays) + .5) / rays; ph = np.arange(rays) * 2.39996; D = np.stack([np.sqrt(g) * np.cos(ph), np.sqrt(g) * np.sin(ph), np.sqrt(1 - g)], 1); a = np.zeros(len(m.P))
    for i, (p, n) in enumerate(zip(m.P, m.N)):
        if not np.isfinite(n).all() or np.linalg.norm(n) < .5: a[i] = 1; continue
        M = frame(n); o = Vector(p + n * .014); hit = 0.0
        for q in D @ M.T:
            h = tree.ray_cast(o, Vector(q), reach)
            if h[0] is not None: hit += 1 - h[3] / reach
        a[i] = 1 - strength * hit / rays
    m.ao = np.clip(m.ao * a, .06, 1); return m
