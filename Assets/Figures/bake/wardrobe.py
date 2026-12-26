from forge import *

PX = 1 / ATLAS
def area(x, y, w, h): return (x * PX, y * PX, w * PX, h * PX)
SKIN = [area(i * 640, 0, 640, 1192) for i in range(6)]
EYES = [area(3840, i * 256, 256, 256) for i in range(4)]
HAND, ARM = area(0, 1200, 512, 512), area(512, 1200, 256, 256)
HAIR = {n: area(768 + i * 512, 1200, 512, 512) for i, n in enumerate(["short02", "short04", "long01", "viking", "sigmund"])}
HAIR["pony"] = area(3328, 1200, 512, 512); HAIR["stache"] = area(512, 1456, 256, 256); HAIR["scruffy"] = area(3840, 1024, 256, 176)
DEVICE = area(0, 3570, 512, 512)
CLOTH = {}
def place(names, y, x=0):
    for n in names:
        Q = np.load(HOME + f"/work/sim-{n}.npz")["Q"]; wrap = n.split("-")[0] not in ("cloak", "cape")
        c = np.concatenate([Q, Q[:, :1]], 1) if wrap else Q
        w = int(np.linalg.norm(np.diff(c, axis=1), axis=-1).sum(1).mean() * DENSITY); h = int(np.linalg.norm(np.diff(Q, axis=0), axis=-1).sum(0).mean() * DENSITY)
        w, h = min(w, ATLAS - x), h
        CLOTH[n] = (Q, wrap, area(x, y, w - 8, h - 8)); x += w
    return x
place(["tunic-a", "tunic-b", "surcoat-a", "hauberk-a"], 1720)
place(["cloak-a", "cape-a", "sleeve-a", "sleeve-b", "mailsleeve-a", "trouser-a"], 1720 + 860)

TORSO, ARMS, LEGS = [0, 1, 2, 3, 6, 10, 14, 18], [3, 6, 7, 8, 9], [0, 14, 15, 16]
def skirt(P, A):
    y = P[:, 1]; A = A.copy(); A[:, [7, 11]] *= (smooth(.125, .175, np.abs(P[:, 0])) * smooth(1.36, 1.42, y))[:, None]; t = smooth(1.0, .80, y); side = smooth(-.15, .15, P[:, 0]); legs = .94 * t
    hips = A[:, 0] + A[:, 1] + A[:, 14] + A[:, 18]; low = y < 1.0; B = A.copy()
    B[low, 14] = (hips * legs * side)[low]; B[low, 18] = (hips * legs * (1 - side))[low]; B[low, 0] = (hips * (1 - legs) * smooth(1.0, .9, y) + A[:, 0] * smooth(.9, 1.0, y))[low]; B[low, 1] = (A[:, 1] * smooth(.9, 1.0, y))[low]
    return B / np.maximum(B.sum(1, keepdims=True), 1e-9)
def drape(P, A):
    B = np.zeros_like(A); t = smooth(1.42, .75, P[:, 1]); s = smooth(-.12, .12, P[:, 0]); top = 1 - t
    B[:, 3] = .72 * top + .25 * t; B[:, 2] = .2 * t; B[:, 0] = .55 * t; B[:, 6] = .28 * top * s; B[:, 10] = .28 * top * (1 - s)
    return B

def torso(n, mat, tint, nu=40, nv=34, thick=.006, **k): 
    Q, w, r = CLOTH[n]; return Sheet(Q, w, r, nu, nv, mat, tint, allow=TORSO, thick=thick, table=skirt, loose=lambda v: smooth(.55, 1, v) * .7, **k)

def flipx(m):
    o = m.copy(); o.P[:, 0] *= -1; o.N[:, 0] *= -1; o.F = o.F[:, ::-1]
    sw = np.arange(24); sw[6:10], sw[10:14], sw[14:18], sw[18:22], sw[22], sw[23] = range(10, 14), range(6, 10), range(18, 22), range(14, 18), 23, 22
    o.J = sw[o.J]; return o

TR = {}
def shell(y0=-.25, offset=.012):
    if "skull" not in TR:
        keep = (BW[BF][:, :, 5].mean(1) > .5); TR["skull"] = BVHTree.FromPolygons([Vector(p) for p in MEN], [tuple(dict.fromkeys(f)) for f in BF[keep].tolist()])
    return TR["skull"]
CROWN = np.array([0, 1.650, .012])
def skull(theta, e, pad):
    t = shell(); out = np.zeros(np.broadcast(theta, e).shape + (3,)); theta, e = np.broadcast_arrays(theta, e)
    R = np.zeros(theta.shape)
    for i in np.ndindex(theta.shape):
        d = np.array([np.sin(theta[i]) * np.cos(e[i]), np.sin(e[i]), np.cos(theta[i]) * np.cos(e[i])]); h = t.ray_cast(Vector(CROWN), Vector(d), .4); R[i] = h[3] if h[0] else .1
    ears = np.abs(np.abs(np.angle(np.exp(1j * theta))) - 1.62) < .5
    R = np.where(ears & (e < .35), np.minimum(R, .088), R)
    R = relax(R[..., None], 1.5, 1.0, True)[..., 0] + pad
    return CROWN + np.stack([np.sin(theta) * np.cos(e), np.sin(e), np.cos(theta) * np.cos(e)], -1) * R[..., None]

def dome(brow, pad=.014, nu=28, nv=10, shape=None, mat="steel", tint="metal", rim=.0035, ear=None, wear=True):
    u = np.arange(nu) / nu * 2 * np.pi; low = brow(u) if callable(brow) else np.full(nu, brow); v = np.linspace(0, 1, nv)[:, None]
    e = np.radians(90) * (1 - v) + low[None] * v; e = np.minimum(e, np.radians(89.0)); Q = skull(np.broadcast_to(u, e.shape), e, pad)
    if shape is not None: Q = shape(Q, u, v)
    return sheetshell(Q, rim, mat, tint, wear)

def sheetshell(Q, rim=.0035, mat="steel", tint="metal", wear=True, wrap=True, crease=50):
    nv, nu = Q.shape[:2]; n = gridnormal(Q, wrap)
    if ((Q - Q.reshape(-1, 3).mean(0)) * n).sum() < 0: n = -n
    G = np.concatenate([Q + n * rim, (Q[-1:] - n[-1:] * 0), (Q[-3:-1] - n[-3:-1] * rim)[::-1]]); w = np.concatenate([np.full(nv - 1, .0), [1., 1.], [.2, .2]])
    if wrap: G = np.concatenate([G, G[:, :1]], 1)
    s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(G, axis=0), axis=-1).mean(1))]); L = np.linalg.norm(np.diff(G[nv - 1], axis=0), axis=-1).sum(); UV = np.stack(np.broadcast_arrays(np.linspace(0, L, G.shape[1])[None], s[:, None]), -1)
    F = tri(G.shape[0], G.shape[1] - 1 if wrap else G.shape[1], wrap)
    c = np.cross(G.reshape(-1, 3)[F[:, 1]] - G.reshape(-1, 3)[F[:, 0]], G.reshape(-1, 3)[F[:, 2]] - G.reshape(-1, 3)[F[:, 0]])
    nn = np.concatenate([n, n[-1:], -n[-3:-1][::-1]]); nn = np.concatenate([nn, nn[:, :1]], 1) if wrap else nn
    if (c * nn.reshape(-1, 3)[F[:, 0]]).sum() < 0: F = F[:, ::-1]
    return Mesh(G, F, UV, None, mat, tint, np.repeat(w, G.shape[1]) if wear else 0, crease=crease)

def strip(path, width, thick, mat="steel", tint="metal", normal=None, wear=.7, rows=None):
    C = np.array(path, float); T = unit(np.gradient(C, axis=0)); n = unit(np.array(normal, float)) if normal is not None else unit(C - CROWN); n = np.broadcast_to(n, C.shape); n = unit(n - T * (n * T).sum(1, keepdims=True)); b = np.cross(T, n); w = np.broadcast_to(np.asarray(width, float), (len(C),))[:, None]
    ring = [C - b * w / 2, C - b * w * .42 + n * thick, C + b * w * .42 + n * thick, C + b * w / 2]; P = np.stack(ring, 1); s = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(C, axis=0), axis=1))]); UV = np.stack(np.broadcast_arrays(np.array([0, .1, .9, 1])[None] * w.max(), s[:, None]), -1)
    F = tri(len(C), 4, False); q = P.reshape(-1, 3); c = np.cross(q[F[:, 1]] - q[F[:, 0]], q[F[:, 2]] - q[F[:, 0]])
    if (c.sum(0) @ n.mean(0)) < 0 or (c * np.repeat(n, 4, 0)[F[:, 0]]).sum() < 0: F = F[:, ::-1]
    return Mesh(P, F, UV, None, mat, tint, np.tile([1, wear, wear, 1], len(C)))

def meridian(theta, e0, e1, pad, n=9): 
    e = np.linspace(np.radians(e0), np.radians(e1), n); return skull(np.full(n, theta), e, pad)
def ringpath(e, pad, n=28, a0=0, a1=2 * np.pi):
    u = np.linspace(a0, a1, n + 1); return skull(u, np.full(n + 1, np.radians(e)) if not callable(e) else e(u), pad)
def rivets(pts, r=.0045, mat="steel", tint="metal", away=None): return [ball(p, r, mat, 5, True, up=p - CROWN if away is None else away, tint=tint, wear=.8) for p in pts]

BROW = np.radians(8)
def browline(u, front=8, side=-6, back=-22):
    a = np.abs(np.angle(np.exp(1j * u))) / np.pi; return np.radians(np.interp(a, [0, .28, .5, 1], [front, front - 2, side, back]))
def cone(k, p=2.0): return lambda Q, u, v: Q + np.array([0, 1, 0]) * (k * np.clip(1 - v, 0, 1) ** p)[..., None]
def nasal(y1=1.592, w=.022):
    m = strip([[0, 1.668, .125], [0, 1.650, .131], [0, 1.625, .137], [0, y1 + .008, .143], [0, y1, .142]], [.034, .026, w, w * 1.15, w * .7], .004, normal=[0, .1, 1], wear=.12); m.N = unit(m.N + np.stack([np.clip(m.P[:, 0] / w * 2, -1, 1) * .7, 0 * m.P[:, 0] - .25, 0 * m.P[:, 0]], 1)); m.ao[:] = .42; return m
def plate(theta0, theta1, e0, e1, pad, rim=.003, shape=None, nu=6, nv=6, mat="steel", tint="metal"):
    u = np.linspace(theta0, theta1, nu); v = np.linspace(0, 1, nv)[:, None]; mid = (theta0 + theta1) / 2
    k = np.ones((nv, 1)) if shape is None else shape(v); th = mid + (u[None] - mid) * k; Q = skull(th, np.radians(e0 + (e1 - e0) * v) * np.ones((1, nu)), pad)
    return sheetshell(Q, rim, mat, tint, True, False)

def curtain(rect, a0=.55, a1=2 * np.pi - .55, drop=.24, e=2, nu=30, nv=12, mat="mail", tint="metal", flare=.075, face=False):
    NU, NV = 64, 28; u = np.linspace(a0, a1, NU); top = skull(u, np.full(NU, np.radians(e)), .014); v = np.linspace(0, 1, NV)
    c = np.array([0, 0, -.012]); out = np.stack([np.sin(u), 0 * u, np.cos(u)], -1); Q = np.zeros((NV, NU, 3)); rng = np.random.default_rng(3)
    fold = np.sin(u * 9) * .008 + np.sin(u * 5 + 1) * .010
    for j, t in enumerate(v):
        y = top[:, 1] - drop * t; r0 = np.hypot(top[:, 0], top[:, 2] - c[2]); neck = .080 + .008 * np.cos(u * 2)
        r = r0 * (1 - smooth(0, .45, t)) + np.maximum(neck, r0 * .70) * smooth(0, .45, t) + (flare + .012) * smooth(.62, 1, t) ** 1.6 * (1 + .55 * np.abs(np.sin(u))) + fold * smooth(.1, .8, t)
        Q[j] = c + out * r[:, None]; Q[j, :, 1] = y - .012 * np.abs(np.sin(u)) * smooth(.6, 1, t) * 0
    def tab(P, A):
        B = np.zeros_like(A); t = smooth(1.60, 1.47, P[:, 1]); B[:, 5] = 1 - t; B[:, 4] = .5 * t; B[:, 3] = .5 * t; return B
    s = Sheet(Q, False, (0, 0, (a1 - a0) * .13, drop), nu, nv, mat, tint, (False, True), thick=.004, table=tab); s.free = True; return s

def hood(up=True, pad=.013):
    NU, NV = 72, 60; u = np.arange(NU) / NU * 2 * np.pi; Q = np.zeros((NV, NU, 3)); rng = np.random.default_rng(8); w = relax(rng.normal(size=(NV, NU, 1)), 3, 2, True)[..., 0]; w /= w.std()
    head = int(.58 * NV); throat = np.array([0, 1.508, .072]); neck = None
    for j in range(head):
        f = 90 * j / (head - 1); tall = np.interp(f, [0, 15, 30, 53, 76, 90], [.238, .278, .270, .246, .186, .160]); wide = np.interp(f, [0, 15, 30, 53, 76, 90], [.081, .092, .097, .097, .087, .080]); a = np.radians(f); d = np.array([0, np.cos(a), -np.sin(a)]); c = throat + d * tall / 2 + np.array([0, 0, .030]) * (1 - f / 90) ** 2
        p = c + np.sin(u)[:, None] * np.array([wide, 0, 0]) + np.cos(u)[:, None] * d * tall / 2
        q = p - CROWN; r = np.linalg.norm(q, axis=1); th = np.arctan2(q[:, 0], q[:, 2]); e = np.arcsin(q[:, 1] / r); least = np.linalg.norm(skull(th, e, pad) - CROWN, axis=1); on = smooth(1.50, 1.56, p[:, 1]); Q[j] = CROWN + q * (np.where(r < least, least / r, 1) * on + 1 - on)[:, None]
    f = np.linspace(0, 1, head)[:, None]; low = smooth(1.70, 1.55, Q[:head, :, 1]); ph = f * 4.2 * np.pi + .9 * np.sin(2 * u + .7) + .8 * w[:head]; roll = (1 - np.abs(np.cos(ph))) ** .8; away = unit(Q[:head] - CROWN); Q[:head] += away * (roll * (.0025 + .0125 * low) * smooth(0, .10, f) + .004 * smooth(.09, 0, f))[..., None]; slack = np.exp(-((f - .52) / .20) ** 2) * np.clip(np.cos(u), 0, 1) ** 3; Q[:head] += slack[..., None] * np.array([0, .006, -.022]); Q[:head, :, 0] += .005 * np.sin(f * 7 + 1) * np.clip(np.cos(u), 0, 1)
    neck = Q[head - 1].copy(); ph = u + np.pi
    for j in range(head, NV):
        s = (j - head + 1) / (NV - head); out = 1 - (1 - s) ** 2.1; fold = (1 - 2 * np.abs(np.cos(3.5 * u + .9 * np.sin(2 * u) + .6)) ** .8) * .75 + np.cos(5 * u + 2.1) * .40 + .25 * np.cos(17 * u + 3 * s); tip = np.stack([np.sin(u) * .262, 1.372 + .014 * np.cos(3 * u + 1) + .010 * np.cos(7 * u + .6) + .030 * np.abs(np.sin(u)), -np.cos(u) * .196 - .022], -1)
        p = neck * (1 - out) + tip * out; p[:, 1] = neck[:, 1] * (1 - s ** 1.25) + tip[:, 1] * s ** 1.25; h = unit(np.stack([np.sin(u), 0 * u, -np.cos(u)], -1)); Q[j] = p + h * (.024 * fold * smooth(0, .8, s))[:, None]
    Q += gridnormal(Q, True) * (w * .0022)[..., None]
    return relax(Q, .8, .8, True)

def leaf(length, width, thick, tip=.12, ridge=True, n=9, waist=0.0, curve=0.0, back=1.0):
    z = np.linspace(0, 1, n); w = width / 2 * (1 - .18 * z) * np.clip((1 - z) / tip, 0, 1) ** .62 * (1 - waist * np.sin(np.pi * z)); w[-1] = .0004; t = thick / 2 * (1 - .45 * z); t[-1] = .0004
    P = []
    for a, b, zz in zip(w, t, z):
        ring = [(a, 0), (a * .55, b * .9), (0, b * (.62 if ridge == "fuller" else 1)), (-a * .55 * back, b * .9), (-a * back, 0), (-a * .55 * back, -b * .9), (0, -b * (.62 if ridge == "fuller" else 1)), (a * .55, -b * .9), (a, 0)]
        P.append([(x + curve * zz ** 2, y, zz * length) for x, y in ring])
    P = np.array(P); UV = np.stack([P[..., 0] + width, P[..., 2]], -1); wear = np.tile([1, .25, .1, .25, 1, .25, .1, .25, 1], n)
    m = Mesh(P, tri(n, 8, True)[:, ::-1], UV, None, "steel", "metal", wear, crease=22); x = (m.P[:, 0] - curve * (m.P[:, 2] / length) ** 2) / (width / 2); up = np.where(np.abs(m.N[:, 1:2]) > 1e-3, np.sign(m.N[:, 1:2]), 0); m.N = unit(m.N * .6 + np.stack([np.clip(x, -1, 1) * .42, 0 * x, .10 * np.sin(m.P[:, 2] * 7)], 1) + np.concatenate([0 * up, up * .4, 0 * up], 1)); return m
EDGE = np.stack([np.array([-R2, -R2, 0]), np.array([R2, -R2, 0]) , np.array([0, 0, 1.])], 1)
def handled(m, people, left=False, size=1.0): 
    r = rest(people); return m.copy().move(np.eye(3) * size, r[23 if left else 22]).bind(23 if left else 22)
def wrapgrip(z0, z1, r, n=8, turns=9, mat="leather", tint="leather"):
    z = np.linspace(z0, z1, turns * 2 + 1); return lathe([(r * (1 + .07 * (i % 2)), a) for i, a in enumerate(z)], n, mat, tint, wear=.3, crease=70)
def pole(z0, z1, r0, r1, n=7, mat="wood", seg=7, bow=.004, tint="none"):
    z = np.linspace(z0, z1, seg); return tube([(np.sin(a * 2.3) * bow, np.cos(a * 3.1) * bow, a) for a in z], np.linspace(r0, r1, seg), n, mat, tint, crease=70)

def sword(length=.76, width=.052, guard=.19, tip=.12, ridge="fuller", pommel="disc"):
    b = leaf(length, width, .0062, tip, ridge, 10).move(None, (0, 0, .055)); p = [b, wrapgrip(-.055, .048, .0135)]
    p.append(tube([(-guard / 2, 0, .058), (-guard * .25, 0, .053), (0, 0, .051), (guard * .25, 0, .053), (guard / 2, 0, .060)], [.0062, .0068, .0085, .0068, .0062], 6, "steel", "metal", crease=30, wear=.6))
    p.append(lathe([(.002, -.013), (.019, -.010), (.024, -.004), (.024, .004), (.019, .010), (.002, .013)], 12, "steel", "metal", frame((0, 1, 0)), (0, 0, -.075), wear=.6) if pommel == "disc" else ball((0, 0, -.068), .019, n=8, tint="metal"))
    return join(p).move(EDGE)
def cleaver():
    n = 8; z = np.linspace(0, 1, n); e = .030 + .034 * z ** 1.5 + .004 * np.sin(z * 17); e[-1] = .018; b = -.020 - .004 * z + .003 * np.sin(z * 23); t = np.full(n, .0045); P = []
    for a, c, h, q in zip(e, b, t, z): P.append([(a, 0, q * .60), (a - .014, h, q * .60), (c, h, q * .60 - .012 * (q == 1)), (c, -h, q * .60 - .012 * (q == 1)), (a - .014, -h, q * .60), (a, 0, q * .60)])
    P = np.array(P); m = Mesh(P, tri(n, 5, True)[:, ::-1], np.stack([P[..., 0] + .1, P[..., 2]], -1), None, "iron", "metal", np.tile([1, .4, .2, .2, .4, 1], n), crease=25).move(None, (0, 0, .06))
    cap = Mesh(P[-1][:5], [(0, 1, 2), (0, 2, 3), (0, 3, 4)], P[-1][:5, :2], None, "iron", "metal", 1).move(None, (0, 0, .06))
    return join([m, cap, wrapgrip(-.07, .062, .016, 7, 7), lathe([(.003, -.092), (.021, -.088), (.022, -.075), (.014, -.068)], 7, "iron", "metal")]).move(EDGE)
def spear(length=2.15, head=.24, width=.044, grip=.42):
    a, b = -length * grip, length * (1 - grip)
    return join([pole(a, b, .0135, .0125, 7, seg=9), leaf(head, width, .010, .55, True, 8, -.25).move(None, (0, 0, b + .05)), lathe([(.0145, b - .07), (.0150, b - .065), (.0140, b), (.0075, b + .065)], 7, "steel", "metal", wear=.4), lathe([(.014, a + .06), (.0155, a + .055), (.0145, a + .01), (.003, a - .035)], 6, "iron", "metal")]).move(EDGE)
def axehead(z, reach=.105, high=.075, drop=.095, thick=.013, beard=.02, mat="steel"):
    c = np.array([(-.018, .022), (.022, .020), (.5 * reach, .026), (.85 * reach, high * .82), (reach, high), (reach * 1.09, high * .35), (reach * 1.09, -drop * .4), (reach * .97, -drop), (reach * .80, -drop * .80), (.42 * reach, -.024 - beard), (.022, -.022), (-.018, -.020)])
    t = np.array([1, 1, .62, .22, .04, .03, .03, .04, .22, .62, 1, 1]) * thick; n = len(c); P = np.concatenate([np.column_stack([c[:, 0], t, c[:, 1]]), np.column_stack([c[:, 0], -t, c[:, 1]])]); F = []
    order = [(0, 1, 11), (1, 10, 11), (1, 2, 10), (2, 9, 10), (2, 3, 9), (3, 8, 9), (3, 4, 8), (4, 7, 8), (4, 5, 7), (5, 6, 7)]
    F += [(a, d, b) for a, b, d in order] + [(a + n, b + n, d + n) for a, b, d in order]
    for i in range(n): j = (i + 1) % n; F += [(i, j, j + n), (i, j + n, i + n)]
    w = np.tile((t < .3 * thick) * 1.0 + .15, 2); return Mesh(P, F, P[:, [0, 2]] + .2, None, mat, "metal", w, crease=28).move(None, (0, 0, z))
def axe(length=.72, grip=.18, **k):
    a, b = -grip, length - grip; return join([pole(a, b, .0155, .0135, 7, seg=7, bow=.007), axehead(b - .04, **k), wrapgrip(-.05, .06, .0165, 7, 6)]).move(EDGE)
def greataxe(length=1.35, grip=.5): return join([pole(-length * grip, length * (1 - grip), .0175, .0165, 8, seg=9), axehead(length * (1 - grip) - .06, .165, .125, .16, .016, .03), axehead(length * (1 - grip) - .06, .07, .012, .012, .015, .0).move(np.diag([-1., 1, 1])), ball((0, 0, -length * grip), .02, "iron", tint="metal")]).move(EDGE)
def hammer(length=.85, grip=.25, big=1.0):
    b = length - grip; q = [(-.030, -.030), (.030, -.030), (.034, 0), (.030, .030), (-.030, .030), (-.034, 0)]; h = slab(np.array(q) * big, .15 * big, .006, "iron", "metal").move(frame((1, 0, 0)), (0, 0, b - .035)); return join([pole(-grip, b, .016, .0155, 7), h, wrapgrip(-.05, .05, .017, 7, 5)]).move(EDGE)
def mallet(): b = .42; return join([pole(-.14, b, .0165, .0155, 7), lathe([(.002, -.10), (.046, -.095), (.052, -.075), (.048, 0), (.052, .075), (.046, .095), (.002, .10)], 10, "wood", M=frame((1, 0, 0)), t=(0, 0, b - .02), wear=.7), lathe([(.0525, -.072), (.0545, -.070), (.0545, -.055), (.0525, -.053)], 10, "iron", "metal", M=frame((1, 0, 0)), t=(0, 0, b - .02)), lathe([(.0525, .053), (.0545, .055), (.0545, .070), (.0525, .072)], 10, "iron", "metal", M=frame((1, 0, 0)), t=(0, 0, b - .02))]).move(EDGE)
def pick():
    b = .55; c = [(-.24, 0, b - .075), (-.15, 0, b - .03), (-.05, 0, b - .008), (.05, 0, b - .008), (.15, 0, b - .03), (.25, 0, b - .085)]; return join([pole(-.32, b, .0175, .017, 7), tube(c, [.003, .011, .017, .017, .011, .003], 5, "iron", "metal", crease=30, wear=.6)]).move(EDGE)
def mace(): 
    f = [slab([(.012, -.05), (.040, -.028), (.052, 0), (.040, .034), (.012, .05)], .006, .0015, "steel", "metal").move(np.array([[1, 0, 0], [0, 0, 1], [0, 1, 0]]).astype(float)).move(rot((0, 0, 1), a), (0, 0, .47)) for a in np.arange(6) * np.pi / 3]
    return join([pole(-.13, .43, .0135, .0125, 7, "iron", tint="metal"), wrapgrip(-.10, .06, .0155, 7, 8)] + f + [ball((0, 0, .53), .013, tint="metal"), ball((0, 0, -.135), .018, tint="metal")]).move(EDGE)
def glaive(): return join([pole(-1.0, .85, .014, .013, 7, seg=9), leaf(.50, .046, .008, .5, True, 9, 0, .05, .55).move(None, (0, 0, .92)), lathe([(.0145, .80), (.017, .81), (.0145, .90), (.010, .94)], 8, "brass", "metal")]).move(EDGE)
def longknife(): return join([leaf(.36, .040, .007, .4, True, 7, 0, .02, .5).move(None, (0, 0, .05)), wrapgrip(-.055, .05, .0135, 7, 6)]).move(EDGE)

FACE = np.stack([np.array([R2, -R2, 0]), np.array([0, 0, 1.]), np.array([R2, R2, 0])], 1)
def boss(r=.075, h=.052, n=14): return join([lathe([(.004, h), (r * .45, h * .92), (r * .8, h * .55), (r * .93, h * .12), (r * 1.0, .004), (r * 1.32, .003), (r * 1.34, 0)], n, "steel", "metal", wear=[.7, .4, .2, 0, 0, .5, 1])] + [ball((np.cos(a) * r * 1.17, np.sin(a) * r * 1.17, .003), .005, n=5, half=True, tint="metal", wear=1) for a in np.arange(6) * np.pi / 3])
def round_shield(r=.43, dish=.05, rim="leather", planks=True):
    n = 28; a = np.arange(n) / n * 2 * np.pi; d = lambda p: dish * (1 - (p ** 2).sum(1) / r ** 2)
    rr = [0.0, .35 * r, .7 * r, r]; P, U, F = [], [], []; O = []
    for side, h in ((1, .0055), (-1, -.0055)):
        m = lathe([(max(q, .0005), dish * (1 - (q / r) ** 2) * side * 1.0 + 0) for q in rr], n, "wood", "device" if side > 0 else "none"); m.P[:, 2] = d(m.P[:, :2]) + h; m.UV = np.array(DEVICE[:2]) + (m.P[:, :2] / (2 * r) + .5) * np.array([1, -1]) * np.array(DEVICE[2:]) + np.array([0, DEVICE[3]]) if side > 0 else m.P[:, :2] + r
        m.N = unit(np.column_stack([m.P[:, :2] * 2 * dish / r ** 2, np.ones(len(m.P))])) * side
        c = np.cross(m.P[m.F[:, 1]] - m.P[m.F[:, 0]], m.P[m.F[:, 2]] - m.P[m.F[:, 0]])[:, 2].sum()
        if c * side < 0: m.F = m.F[:, ::-1]
        m.at[:] = side > 0; O.append(m)
    th = np.linspace(0, 2 * np.pi, n + 1); edge = tube([(np.cos(t) * r, np.sin(t) * r, 0) for t in th], .0115, 6, rim, "leather" if rim == "leather" else "metal", flat=1.0, cap=False, up=(0, 0, 1), crease=70, wear=.7)
    bar = [tube([(0, -r * .7, dish * .5 - .012), (0, -.1, dish - .03), (0, 0, 0), (0, .1, dish - .03), (0, r * .7, dish * .5 - .012)], [.012, .013, .014, .013, .012], 6, "wood")]
    return O + [edge, boss().move(None, (0, 0, dish + .005))] + bar
def curved(outline, bend, thick=.011, rim="leather", rows=9, cols=7, studs=True, mat="wood", rough=0.0):
    top, bot = outline[0][0], outline[-1][0]; y = np.linspace(top, bot, rows); w = np.interp(-y, [-a for a, _ in outline], [b for _, b in outline]); u = np.linspace(-1, 1, cols); rng = np.random.default_rng(4)
    X = w[:, None] * u; Y = np.broadcast_to(y[:, None], X.shape).copy(); W = max(b for _, b in outline); Z = -bend * (X / W) ** 2
    if rough: Y[0] += rng.normal(0, rough, cols); Y[-1] += rng.normal(0, rough, cols)
    O = []
    n = unit(np.stack([2 * bend * X / W ** 2, 0 * X, np.ones_like(X)], -1)); C = np.stack([X, Y, Z], -1)
    for side in (1, -1):
        P = C + n * side * thick / 2; F = tri(rows, cols, False); q = P.reshape(-1, 3); c = np.cross(q[F[:, 1]] - q[F[:, 0]], q[F[:, 2]] - q[F[:, 0]])[:, 2].sum(); F = F[:, ::-1] if c * side < 0 else F
        uv = np.stack([(X / (2 * W) + .5) * DEVICE[2] + DEVICE[0], (.5 - Y / (top - bot) - (0 if True else 0)) * DEVICE[3] + DEVICE[1]], -1) if side > 0 else np.stack([X + W, Y + 2], -1)
        if side > 0: uv[..., 1] = DEVICE[1] + (top - Y) / (top - bot) * DEVICE[3]
        O.append(Mesh(P, F, uv, (n * side).reshape(-1, 3), mat, "device" if side > 0 else "none", 0)); O[-1].at[:] = side > 0
    loop = np.concatenate([C[0], C[1:, -1], C[-1][::-1][1:], C[1:-1, 0][::-1], C[:1, 0]]); keep = np.concatenate([[True], np.linalg.norm(np.diff(loop, axis=0), axis=1) > .004]); O.append(tube(loop[keep], .0095, 5, rim, "leather" if rim == "leather" else "metal", cap=False, up=(0, 0, 1), crease=70, wear=.7))
    O.append(tube([(0, -.085, -.008), (0, -.055, -.040), (0, 0, -.046), (0, .055, -.040), (0, .085, -.008)], .010, 6, "leather", "leather"))
    if W > .22: q = -W * .72; O.append(strip([(q, -.085, -bend * .5 - .004), (q, -.080, -.055), (q, -.050, -.096), (q, 0, -.108), (q, .050, -.096), (q, .080, -.055), (q, .085, -bend * .5 - .004)], .040, .004, "leather", "leather", normal=None)); O += [ball((x, y0, -bend * (x / W) ** 2 - thick / 2), .007, n=5, half=False, tint="metal") for x, y0 in ((q, -.09), (q, .09), (0, -.09), (0, .09))]
    if studs: O += [ball((x * .32 * W, y0, -bend * .1 + thick / 2), .006, n=5, half=True, tint="metal") for x in (-1, 1) for y0 in (-.06, .06)]
    return O
def kite(): return [m.move(None, (0, 0, .045)) for m in curved([(.36, .10), (.345, .20), (.28, .275), (.12, .29), (-.15, .245), (-.45, .13), (-.68, .035), (-.74, .008)], .09, rows=12)]
def heater(): return [m.move(None, (0, 0, .045)) for m in curved([(.30, .255), (.10, .26), (-.10, .225), (-.28, .13), (-.40, .012)], .07, rows=9)]
def slabshield(): 
    m = curved([(.50, .26), (.2, .285), (-.2, .28), (-.52, .24)], .05, .020, "iron", 7, 7, False, rough=.035); 
    for y in (.27, -.27): m.append(strip([(x, y + .01 * np.sin(x * 9), -.05 * (x / .285) ** 2 + .010) for x in np.linspace(-.27, .27, 7)], .048, .004, "iron", normal=(0, 0, 1)))
    return [q.move(None, (0, 0, .05)) for q in m + [boss(.085, .06).move(None, (0, 0, .012))]]
def buckler(): return [m.move(None, (0, 0, .015)) for m in round_shield(.20, .035, "iron")]
def shielded(ms): return join(ms).move(FACE)
def bow(half=.84, belly=.16, recurve=0.0, r=.0135):
    t = np.linspace(-1, 1, 21); x = belly * (1 - t ** 2) * 1.0; f = lambda t: belly * (1 - np.abs(t) ** 1.9) + recurve * np.clip(np.abs(t) - .78, 0, 1) ** 1.3 * 3.2
    c = [(0, f(a) - belly, a * half) for a in t]; rad = r * (1 - .58 * np.abs(t) ** 1.4); limb = tube(c, rad, 7, "wood", "none", flat=.85, crease=70, wear=.15)
    tips = [tube([(0, f(s) - belly, s * half * .985), (0, f(s) - belly + .012, s * half * 1.012)], [.007, .004], 5, "bone") for s in (-1, 1)]
    s = [(0, f(1) - belly - .001, half * .99), (0, f(1) - belly, half * .5), (0, f(1) - belly, .02), (0, f(1) - belly, -.02), (0, f(1) - belly, -half * .5), (0, f(1) - belly - .001, -half * .99)]
    string = tube(s, .0016, 3, "string", cap=False, crease=80); string.thin[:] = np.clip(1 - np.abs(string.P[:, 2]) / half, 0, 1)
    B = np.stack([np.array([R2, -R2, 0]), np.array([-R2, -R2, 0]), np.array([0, 0, 1.])], 1)
    return join([limb, wrapgrip(-.055, .055, r * 1.12, 8, 7), string] + tips).move(B)
def quiver(n=9, hip=False):
    n = (n, 6, 3)[COARSE[0]]; rng = np.random.default_rng(2); body = lathe([(.040, 0), (.048, .01), (.052, .25), (.056, .50), (.054, .515), (.046, .50), (.044, .30)], 10, "leather", "leather", wear=[.8, .4, .1, .5, 1, .5, 0], crease=60); P = [body, lathe([(.053, .44), (.060, .445), (.060, .47), (.053, .475)], 10, "leather", "clothB", wear=.5)]
    for i in range(n):
        a = i * 2.4; r = .034 * np.sqrt((i + .5) / n); x, y = np.cos(a) * r, np.sin(a) * r; top = .70 + rng.uniform(-.03, .03); P.append(tube([(x, y, .3), (x * 1.35, y * 1.35, top)], .0040, 4, "wood", cap=True)); o = np.array([x * 1.35, y * 1.35, top])
        for k in range(3): b = a + k * 2.094; d = np.array([np.cos(b), np.sin(b), 0]); q = [o - [0, 0, .012], o + d * .013 - [0, 0, .030], o + d * .013 - [0, 0, .085], o - [0, 0, .105]]; P.append(Mesh(np.array(q + q), [(0, 1, 2), (0, 2, 3), (6, 5, 4), (7, 6, 4)], np.zeros((8, 2)), None, "bone", "none", 0, thin=.8, crease=20))
    m = join(P); M = frame(unit([-.42, 1, -.12]), (1, 0, 0)); m.move(M, (.09, 1.02, -.175)); 
    b = strap([( .095, 1.13, .13), (.02, 1.22, .155), (-.07, 1.35, .12), (-.10, 1.455, .02), (-.07, 1.42, -.10), (.02, 1.26, -.145), (.10, 1.10, -.12), (.155, 1.06, .0), (.095, 1.13, .13)], .034, pad=.060, deep=.018); return join([m.bind(3), b])
def onbody(P, pad=.012, mask=None):
    if "trunk" not in TR:
        k = (BW[BF][:, :, [7, 8, 9, 11, 12, 13]].sum(2).mean(1) < .5); TR["trunk"] = BVHTree.FromPolygons([Vector(p) for p in MEN], [tuple(dict.fromkeys(f)) for f in BF[k].tolist()])
    out, N = [], []
    for p in np.array(P, float):
        h = TR["trunk"].find_nearest(Vector(p)); n = np.array(h[1]); n = n if n @ (p - np.array([0, p[1], 0])) > 0 else -n; out.append(np.array(h[0]) + n * pad); N.append(n)
    return np.array(out), np.array(N)
def strap(pts, width, pad=.030, mat="leather", tint="leather", thick=.004, deep=0):
    C = np.array(pts, float); s = np.linspace(0, len(C) - 1, (len(C) - 1) * (4, 2, 1)[COARSE[0]] + 1); C = cubic(C[:, None], s, 0, False)[:, 0]; Q, N = onbody(C, pad); Q = relax(Q[:, None], 0, (1.5, .7, .3)[COARSE[0]], False)[:, 0]; T = unit(np.gradient(Q, axis=0)); N = unit(relax(N[:, None], 0, 2, False)[:, 0]); B = np.cross(T, N); w = width / 2
    ring = [Q - B * w - N * deep, Q - B * w * .9 + N * thick, Q + B * w * .9 + N * thick, Q + B * w - N * deep]; P = np.stack(ring, 1); L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Q, axis=0), axis=1))]); UV = np.stack(np.broadcast_arrays(np.array([0, .1, .9, 1])[None] * width, L[:, None]), -1); F = tri(len(Q), 4, False); q = P.reshape(-1, 3)
    if (np.cross(q[F[:, 1]] - q[F[:, 0]], q[F[:, 2]] - q[F[:, 0]]) * np.repeat(N, 4, 0)[F[:, 0]]).sum() < 0: F = F[:, ::-1]
    return Mesh(P, F, UV, None, mat, tint, np.tile([1, .4, .4, 1], len(Q))).skin(TORSO)
def belt(y=1.045, width=.042, pad=.021, seed=0, gear=("pouch", "knife"), tint="leather"):
    a = np.linspace(0, 2 * np.pi, 33); C = np.stack([np.sin(a) * .22, np.full(33, y) - .008 * np.cos(a), np.cos(a) * .2], 1); Q, N = onbody(C, pad); Q[:, 1] = C[:, 1]; Q = np.concatenate([Q[:-1]] * 3); Q = relax(Q[:, None], 0, 1.4, False)[32:65, 0]; N = unit(np.stack([np.sin(a), 0 * a, np.cos(a)], 1)); up = np.array([0, 1., 0]); w = width / 2; ring = [Q - up * w, Q - up * w * .88 + N * .005, Q + up * w * .88 + N * .005, Q + up * w]
    P = np.stack(ring, 1); L = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(Q, axis=0), axis=1))]); UV = np.stack(np.broadcast_arrays(np.array([0, .1, .9, 1])[None] * width, L[:, None]), -1); out = [Mesh(P, tri(33, 4, False)[:, ::-1], UV, None, "leather", tint, np.tile([1, .4, .4, 1], 33))]
    c = np.cross(out[0].P[out[0].F[:, 1]] - out[0].P[out[0].F[:, 0]], out[0].P[out[0].F[:, 2]] - out[0].P[out[0].F[:, 0]]) * out[0].N[out[0].F[:, 0]]
    at = lambda ang: (Q[int(round(ang / (2 * np.pi) * 32)) % 32], N[int(round(ang / (2 * np.pi) * 32)) % 32])
    q, n = at(0); ob = lambda n: np.stack([np.cross(up, n), up, n], 1)
    r = [(-.022, -.026), (.022, -.026), (.022, .026), (-.022, .026), (-.022, -.026)]; out.append(tube([(x, y0, .009) for x, y0 in r], .0035, 5, "brass", "metal", cap=False, wear=.6).move(ob(n), q)); out.append(tube([(-.022, 0, .010), (.024, 0, .012)], .0028, 4, "brass", "metal").move(ob(n), q))
    out.append(strap_end := slab([(-.016, 0), (.016, 0), (.017, -.16), (0, -.19), (-.017, -.16)], .004, .001, "leather", tint).move(ob(n), q + n * .006 + np.array([.045, -.005, 0])))
    for g, ang in zip(gear, (5.35, 1.15, 4.45, 2.2, .75)):
        q, n = at(ang); M = ob(n)
        if g == "pouch":
            m = slab([(-.045, .035), (.045, .035), (.054, -.03), (.046, -.085), (0, -.098), (-.046, -.085), (-.054, -.03)], .045, .013, "leather", tint, dome=lambda p: .010 * (1 - (p[:, 0] / .06) ** 2)); f = slab([(-.049, .043), (.049, .043), (.054, -.015), (.030, -.048), (0, -.055), (-.030, -.048), (-.054, -.015)], .007, .002, "leather", tint).move(None, (0, 0, .031)); k = ball((0, -.040, .036), .007, "brass", half=True, tint="metal"); out.append(join([m, f, k]).move(M, q + n * .030 - up * .03))
        elif g == "knife":
            m = join([slab([(-.018, 0), (.018, 0), (.015, -.15), (0, -.19), (-.014, -.15)], .014, .004, "leather", tint), tube([(0, .0, 0), (.004, .055, 0), (.002, .105, 0)], [.011, .010, .012], 6, "wood"), lathe([(.013, -.002), (.015, .002), (.013, .008)], 6, "brass", "metal", frame((0, 1, 0)))]); out.append(m.move(M @ rot((0, 0, 1), .25), q + n * .016 - up * .015))
        elif g == "flask":
            out.append(join([lathe([(.003, -.10), (.034, -.095), (.052, -.055), (.050, -.01), (.022, .03), (.013, .05), (.015, .062), (.004, .064)], 10, "leather", tint, frame((0, 1, 0)), squash=(1, .6), crease=70, wear=.3)]).move(M, q + n * .034 - up * .045))
        elif g == "rope":
            for k in range((3, 2, 1)[COARSE[0]]): t = np.linspace(0, 2 * np.pi, 17); out.append(tube([((.072 + .006 * k) * np.sin(b), -.075 - (.098 + .007 * k) * np.cos(b) * 1.0 + .02, .012 + .012 * k + .004 * np.sin(b * 3 + k)) for b in t], .0075, 5, "string", "none", cap=False, crease=80).move(M, q + n * .016))
        elif g == "horn":
            t = np.linspace(0, 1, 9); out.append(join([tube([(.15 * (a - .5) * 1.6, -.10 - .10 * np.sin(a * np.pi), .03) for a in t], .007 + .030 * t ** 1.4, 9, "bone", "none", crease=70, wear=.2), lathe([(.0375, -.004), (.040, 0), (.0375, .004)], 9, "brass", "metal", frame((.7, .5, 0)), (.12, -.10, .03))]).move(M, q + n * .02))
        elif g == "tools":
            out.append(join([slab([(-.07, .02), (.07, .02), (.075, -.12), (-.075, -.12)], .030, .008, "leather", tint), tube([(-.035, -.05, .005), (-.040, .10, .006)], .010, 6, "wood"), tube([(.0, -.05, .008), (.0, .12, .008)], [.006, .005], 5, "iron", "metal"), tube([(.035, -.05, .005), (.040, .085, .006)], .011, 6, "wood")]).move(M, q + n * .026 - up * .03))
    m = join(out); m.skin([0, 1, 14, 18]); low = m.P[:, 1] < y - .03; return m
