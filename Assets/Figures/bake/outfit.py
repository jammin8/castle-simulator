import json, time, pickle, sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from layer import *

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
bpy.ops.wm.read_factory_settings(use_empty=True)

class Solid:
    def __init__(s, m, r1=.40, r2=.22, small=False): s.m, s.r1, s.r2, s.small = m, r1, r2, small
    def level(s, k):
        if k == 0: return s.m.copy()
        if s.small and k == 2: return None
        return decimate(s.m, max(4 if s.small else 10, int(len(s.m.F) * (s.r1 if k == 1 else s.r2))))
class Swap(Solid):
    def __init__(s, m, r1, alt): s.m, s.r1, s.r2, s.small, s.alt = m, r1, .2, False, alt
    def level(s, k): return s.m.copy() if k == 0 else s.r1.copy() if k == 1 else s.alt.level(2)
class Plain(Solid):
    def __init__(s, m, alt): s.m, s.alt, s.small = m, alt, False
    def level(s, k): return s.m.copy() if k == 0 else s.alt.level(k)
def coarser(make, k):
    COARSE[0] = k
    try: return make()
    finally: COARSE[0] = 0
class Made(Solid):
    def __init__(s, make): s.make, s.m, s.small = make, make(), False; s.was = s.m.P.copy()
    def level(s, k):
        if k == 0: return s.m.copy()
        m = coarser(s.make, k); m.P = m.P + (s.m.P - s.was)[near(m.P, s.was, 1)[0][:, 0]]; return m
class Girdle(Made):
    gear = True
    def __init__(s, make, y): Made.__init__(s, make); s.y = y
    def level(s, k):
        if k < 2: return Made.level(s, k)
        P = s.m.P; k_ = (np.abs(P[:, 1] - s.y) < .035) & (s.m.mat == MAT["leather"]); q = P[k_]; c = np.array([0, s.y, q[:, 2].mean()]); a = np.arctan2(q[:, 0], q[:, 2] - c[2]); r = np.hypot(q[:, 0], q[:, 2] - c[2]); n = 14; u = np.arange(n) / n * 2 * np.pi; R = np.array([np.percentile(r[np.abs(np.angle(np.exp(1j * (a - t)))) < .30], 45) for t in u]) + .006
        ring = lambda dy, dr: c + np.stack([np.sin(u) * (R + dr), 0 * u + dy, np.cos(u) * (R + dr)], 1); V = np.concatenate([ring(-.021, 0), ring(.021, 0)]); F = [f for i in range(n) for f in ((i, (i + 1) % n, n + i), ((i + 1) % n, n + (i + 1) % n, n + i))]; h = unit(np.stack([np.sin(u), 0 * u, np.cos(u)], 1)); m = s.m.pick(near(V, P, 1)[0][:, 0]); m.P, m.F, m.N = V, np.array(F), np.concatenate([h, h]); m.mat[:], m.tint[:], m.ao[:], m.wear[:] = MAT["leather"], TINT["leather"], .8, .3
        x = m.P[m.F]; g = (np.cross(x[:, 1] - x[:, 0], x[:, 2] - x[:, 0]) * m.N[m.F[:, 0]]).sum(1) < 0; m.F[g] = m.F[g][:, ::-1]; e = pieces(s.m); L = [carve(s.m, e == i) for i in range(e.max() + 1)]; o = Made.level(s, 2); rope = o.mat[o.F[:, 0]] == MAT["string"]; return join([m] + [block(q) for q in L if .09 < np.linalg.norm(np.ptp(q.P, 0)) < .40 and q.mat[0] != MAT["string"]] + ([carve(o, rope)] if rope.any() else []))
class Flip:
    def __init__(s, i): s.i = i
    def level(s, k): m = s.i.level(k); return m and flipx(m)
class Below:
    def __init__(s, i, y): s.i, s.y = i, y
    def level(s, k): m = s.i.level(k); return m and carve(m, m.P[m.F][..., 1].mean(1) < s.y + (0, .01, .02)[k])
def pair(i): return [i, Flip(i)]

def cut(n, y0, y1, push, soft=2.0):
    Q, w, r = CLOTH[n]; S = relax(Q, soft, soft, w); S = S + gridnormal(S, w) * push * sgn(S, w); y = S[..., 1].mean(1); rows = np.where((y >= y0) & (y <= y1))[0]; a, b = rows[0], rows[-1] + 1; h = r[3]
    return S[a:b], w, (r[0], r[1] + h * a / len(Q), r[2], h * (b - a) / len(Q))
def sgn(Q, w): n = gridnormal(Q, w); c = Q.mean((0, 1)); return 1 if ((Q - np.array([0, 0, c[2]])) * n * [1, 0, 1]).sum() > 0 else -1
def out(Q, w): return sgn(Q, w)
CINCH = {"tunic-a": .016, "tunic-b": .016, "surcoat-a": .030, "hauberk-a": .025}
for n in CINCH: Q, w, r = CLOTH[n]; CLOTH[n] = (chest(shoulders(settle(Q, w, CINCH[n], .010 if "tunic" in n else .015), w, .009 if "tunic" in n else .013, 1.0 if "tunic" in n else 1.06), w), w, r)
def bag(Q, w, much, hem):
    a = np.arange(Q.shape[1]) / Q.shape[1] * 2 * np.pi; y = Q[..., 1]; n = gridnormal(relax(Q, 4, 4, w), w) * sgn(Q, w); lip = np.exp(-np.where(y > 1.094, (y - 1.094) / .042, (y - 1.094) / .021) ** 2) * much * (1 + .30 * np.sin(5 * a + 1) + .22 * np.sin(11 * a + 2)); gather = smooth(1.03, .98, y) * (.45 + .55 * smooth(.62, .9, y)) * .0075 * (1.25 + np.cos(19 * a + 1.4 * np.sin(3 * a))) + smooth(1.17, 1.10, y) * smooth(1.06, 1.09, y) * .005 * np.cos(23 * a)
    Q = Q + n * (lip + gather)[..., None]; low = smooth(1.0, y.min(), y); Q[..., 1] += low * hem * (.55 * np.sin(2 * a + 1.1) + .35 * np.sin(5 * a + .4) + .25 * np.sin(9 * a)) - np.exp(-((y - 1.085) / .03) ** 2) * much * .35; return Q
for n, much, hem in (("tunic-a", .017, .024), ("tunic-b", .015, .022), ("surcoat-a", .017, .026), ("hauberk-a", .012, .010)): Q, w, r = CLOTH[n]; CLOTH[n] = (bag(Q, w, much, hem), w, r)
def legfit(Q):
    t = bodytree("leg", [14, 15, 16], True); B, N = nearest(t, Q); w = smooth(.52, .43, Q[..., 1:2]); return relax(Q * (1 - w) + (B + N * .009) * w, .5, .5, True)
Q, w, r = CLOTH["trouser-a"]; h = len(Q); CLOTH["trouser-a"] = (legfit(Q[7:]), w, (r[0], r[1] + r[3] * 7 / h, r[2], r[3] * (h - 7) / h))
def spanof(Q, w): c = np.concatenate([Q, Q[:, :1]], 1) if w else Q; return np.linalg.norm(np.diff(c, axis=1), axis=-1).sum(1).mean(), np.linalg.norm(np.diff(Q, axis=0), axis=-1).sum(0).mean()
def limb(n, joints, nu, nv, mat, tint, **k):
    Q, w, r = CLOTH[n]
    if "sleeve" in n:
        h = len(Q); Q, e = raglan(Q, .018 if "mail" in n else .010, "mail" not in n); r = (r[0], r[1] + r[3] * .05, r[2], r[3] * .95)
    if mat == "mail": r = (0, 0, *spanof(Q, w))
    c = Q.mean(1, keepdims=True); o = 1 if ((Q - c) * gridnormal(Q, w)).sum() > 0 else -1
    return Sheet(Q, w, r, nu, nv, mat, tint, allow=joints, out=o, bias=1.0, **k)
def trunk(n, mat, tint, nu=46, nv=36, **k):
    Q, w, r = CLOTH[n]; r = (0, 0, *spanof(Q, w)) if mat == "mail" else r; return Sheet(Q, w, r, nu, nv, mat, tint, allow=TORSO + [7, 11], table=skirt, loose=lambda v: smooth(.5, 1, v) * .75, out=out(Q, w), **k)
def piece(c, mat, tint, nu=40, nv=22, **k):
    Q, w, r = c; r = (0, 0, *spanof(Q, w)) if mat == "mail" else r; return Sheet(Q, w, r, nu, nv, mat, tint, allow=TORSO + [7, 11], table=skirt, out=out(Q, w), **k)

def free(Q, wrap, nu, nv, mat, tint, allow, table=None, **k):
    c = np.concatenate([Q, Q[:, :1]], 1) if wrap else Q; W = np.linalg.norm(np.diff(c, axis=1), axis=-1).sum(1).mean(); H = np.linalg.norm(np.diff(Q, axis=0), axis=-1).sum(0).mean()
    if "out" not in k: ctr = Q.mean(1, keepdims=True); k["out"] = 1 if ((Q - ctr) * gridnormal(Q, wrap)).sum() > 0 else -1
    return Sheet(Q, wrap, (0, 0, W, H), nu, nv, mat, tint, allow=allow, table=table, **k)

def breast():
    Q, w, r = cut("tunic-b", 1.075, 1.415, .016, 7); nu = Q.shape[1]; a = np.arange(nu) / nu * 2 * np.pi; v = np.linspace(0, 1, len(Q))[:, None]; front = np.clip(np.cos(a), 0, 1)[None]
    Q = Q.copy(); Q[..., 2] += .020 * front ** 14 * np.sin(np.pi * np.clip(v * .85 + .15, 0, 1)) + .012 * front ** 2 * np.sin(np.pi * v); u = np.linspace(0, 1, 44, endpoint=False); G = resample(Q, np.linspace(0, 1, 13), u, True)
    m = sheetshell(G, .0035); m.wear = np.clip(m.wear + (np.abs(m.P[:, 0]) < .006) * (m.P[:, 2] > 0) * .5, 0, 1); m.skin([1, 2, 3], .05)
    rim = [tube(np.concatenate([G[k], G[k][:1]]), .0055, 5, "steel", "metal", cap=False, up=(0, 1, 0), crease=70, wear=.8).skin([1, 2, 3], .05) for k in (0, -1)]; P = [m] + rim
    for i in range(3):
        F, w2, r2 = cut("tunic-b", 1.075 - .062 * (i + 1), 1.085 - .052 * i, .022 + .007 * i, 7); g = sheetshell(resample(F, np.linspace(0, 1, 4), u, True), .003); g.skin([0, 1, 14, 18], .05); P.append(g)
    return Solid(join(P), .4, .15)

def jerkin(mat, tint, push=.013, y0=.86): return piece(cut("tunic-b", y0, 1.6, push, 1.2), mat, tint, thick=.007, hem=(True, True))
def yoke(mat, tint, pad=.006, reach=.42, stand=.012, folds=.004, thick=.004):
    nu, nv = 56, 14; u = np.arange(nu) / nu * 2 * np.pi; sn, cs = np.sin(u), np.cos(u); t = bodytree("yoke", [2, 3, 4, 6, 10, 7, 11]); Q = np.zeros((nv, nu, 3)); a = np.stack([sn * .070, 1.500 - .022 * np.clip(cs, 0, 1) + .012 * np.clip(-cs, 0, 1), cs * .074 - .008], 1); b = np.stack([sn * .178 * reach, 1.448 - .058 * np.abs(cs) ** 1.5 * reach, cs * (.095 + .02 * (cs < 0)) * reach + .005], 1)
    for j, s in enumerate(np.linspace(0, 1, nv)): g = a * (1 - s) + b * s; B, N = nearest(t, g); wave = (.5 + .5 * np.cos(5 * u + 4 * s + 1.1 * np.sin(2 * u))) * np.sin(np.pi * min(1, s * 1.1)) * folds + .5 * folds * np.cos(11 * u - 5 * s); Q[j] = B + N * ((pad + .006 * np.exp(-s / .08) + wave) * smooth(.62, .22, s) - .011 * smooth(.40, .72, s))[:, None]
    Q[0, :, 1] += stand; Q[1, :, 1] += stand * .6; Q = relax(Q, .7, .7, True); Q[-1, :, 1] += .003 * np.sin(6 * u + 1)
    s = free(Q, True, 40, 8, mat, tint, [2, 3, 6, 10], thick=thick, hem=(True, True)); s.plain = True; return s
def apron():
    a = np.linspace(-.95, .95, 25); y = np.linspace(1.33, .56, 26); C = np.zeros((26, 25, 3))
    for j, q in enumerate(y):
        wide = .62 if q > 1.06 else 1.0; p = np.stack([np.sin(a * wide) * .3, np.full(25, q), np.cos(a * wide) * .3 + .02], 1); P, N = onbody(p, .026); P[:, 1] = q; low = np.clip((.95 - q) / .4, 0, 1); hz = P[:, 2].max(); P[:, 2] = P[:, 2] * (1 - low) + low * (hz - .10 * (a / .95) ** 2 + .02 + .008 * np.sin(a * 9)); C[j] = P
    return free(relax(C, 1.2, 1.2, False), False, 16, 18, "leather", "leather", TORSO, skirt, out=1 if gridnormal(C, False)[..., 2].mean() > 0 else -1, hem=(True, True), loose=lambda v: smooth(.5, 1, v) * .6)

def ringed(a, b, r0, r1, nu=20, nv=8, bulge=0.0, oval=1.0, wave=0.0):
    a, b = np.array(a, float), np.array(b, float); ax = unit(b - a); f = np.array([0, 0, 1.]); f = unit(f - ax * (f @ ax)); g = np.cross(ax, f); u = np.arange(nu) / nu * 2 * np.pi; Q = []
    for t in np.linspace(0, 1, nv): r = r0 + (r1 - r0) * t + bulge * np.sin(np.pi * t); Q.append(a + (b - a) * t + r * (f * np.cos(u)[:, None] * oval + g * np.sin(u)[:, None]) * (1 + wave * np.sin(u * 5 + t * 9))[:, None])
    return np.array(Q)
SH, EL, WR = MEN_REST = [rest("men")[i] for i in (7, 8, 9)]
mix3 = lambda a, b, t: np.array(a) + (np.array(b) - np.array(a)) * t
def armshell(t0, t1, pad, nu=20, nv=7, clip=None):
    k = BW[BF][:, :, [8, 9]].sum(2).mean(1) > .5
    if "arm" not in TR: TR["arm"] = BVHTree.FromPolygons([Vector(p) for p in MEN], [tuple(dict.fromkeys(f)) for f in BF[k & (MEN[BF][:, :, 0].mean(1) > 0)].tolist()])
    ax = unit(WR - EL); f = unit(np.array([0, 0, 1.])); g = np.cross(ax, f); u = np.arange(nu) / nu * 2 * np.pi; R = np.zeros((nv, nu)); C = []
    for j, t in enumerate(np.linspace(t0, t1, nv)):
        c = mix3(EL, WR, t); C.append(c)
        for i in range(nu): h = TR["arm"].ray_cast(Vector(c), Vector(f * np.cos(u[i]) + g * np.sin(u[i])), .15); R[j, i] = h[3] if h[0] else .04
    R = relax(R[..., None], 1, .6, True)[..., 0] + pad; return np.array(C)[:, None] + R[..., None] * (f * np.cos(u)[:, None] + g * np.sin(u)[:, None])
def vambrace():
    m = sheetshell(armshell(.16, .93, .017), .003).skin([8, 9]); r = armshell(.16, .93, .021); return join([m] + [tube(np.concatenate([r[k], r[k][:1]]), .0045, 5, "steel", "metal", cap=False, up=WR - EL, crease=70, wear=.8).skin([8, 9]) for k in (0, -1)])
def bracer(tint="leather"):
    m = sheetshell(armshell(.36, .95, .011), .0035, "leather", tint).skin([8, 9]); r = armshell(.40, .92, .016, nv=5); return join([m] + [tube(np.concatenate([q, q[:1]]), .0032, 4, "leather", "none", cap=False, up=WR - EL, crease=80).skin([8, 9]) for q in r])

def cuff(a, b, pad, mat, tint): return free(armshell(a, b, pad), True, 22, 5, mat, tint, [8, 9], hem=(True, True), thick=.005)
def boot(top, mat="leather", tint="leather", slouch=.0):
    X = .092; sec = []; ky = [.115, .155, top * .55 + .05, top * .8 + .03, top]; ky = np.maximum.accumulate(np.array(ky) + np.arange(5) * 1e-4); U = np.arange(18) / 18 * 2 * np.pi
    for y in np.linspace(top, .115, max(4, int((top - .115) / .017))):
        r, z = np.interp(y, ky, [.047, .046, .055, .060, .062]), np.interp(y, ky, [-.002, -.006, -.008, -.012, -.012]); low = np.exp(-((y - .15) / .045) ** 2); f = 1 + (.11 * low + .030 + slouch * 1.7) * np.sin(y * 150 + 1.3 * np.sin(U) + .8 * np.cos(2 * U + 1)) + .02 * np.sin(3 * U + y * 24); sec.append(((X, y, z), 0, r * f, r * 1.12 * f))
    for a, c, w, h in [(18, (.085, .012), .044, .062), (32, (.066, .040), .043, .064), (66, (.050, .078), .045, .052), (84, (.038, .125), .049, .038), (90, (.032, .165), .049, .031), (92, (.027, .198), .041, .025), (94, (.024, .222), .025, .019), (95, (.022, .232), .003, .004)]: sec.append(((X + .006 * (c[1] > .1), c[0], c[1]), a, w, h))
    sec = [q for i, x in enumerate(sec) for q in ([((np.array(sec[i - 1][0]) + x[0]) / 2, (sec[i - 1][1] + x[1]) / 2, np.add(sec[i - 1][2], x[2]) / 2 * .965, np.add(sec[i - 1][3], x[3]) / 2 * .90)] if i and sec[i - 1][1] in (32, 66, 84) else []) + [x]]
    nu = 18; u = np.arange(nu) / nu * 2 * np.pi; Q = []
    for (c, a, w, h) in sec:
        h = np.where(np.cos(u) < 0, {18: .070, 32: .100}.get(a, h), h); a = np.radians(a); f = np.array([0, np.sin(a), np.cos(a)]); g = np.array([1., 0, 0]); flat = .62 if a > .5 else 1; sn = np.sign(np.sin(u)) * np.where(np.cos(u) < 0, np.abs(np.sin(u)) ** flat, np.abs(np.sin(u))); p = np.array(c) + np.cos(u)[:, None] * f * np.reshape(h, (-1, 1)) + sn[:, None] * g * np.reshape(w, (-1, 1)); p[:, 1] = np.maximum(p[:, 1], .024); Q.append(p)
    J = lambda P, A: np.stack([smooth(.10, .17, P[:, 1])] * 24, 1)
    def tab(P, A):
        B = np.zeros_like(A); s = smooth(.07, .16, P[:, 1]) * np.maximum(smooth(.15, .04, P[:, 2]), smooth(.14, .22, P[:, 1])); t = smooth(.10, .16, P[:, 2]) * smooth(.16, .11, P[:, 1]) * (1 - s); B[:, 15] = s; B[:, 17] = t; B[:, 16] = 1 - s - t; return B
    b = free(np.array(Q), True, 16, 25 if top < .3 else 35, mat, tint, None, tab, hem=(True, False), thick=.005)
    o = [(-.034, -.046), (0, -.060), (.034, -.044), (.040, -.01), (.038, .05), (.050, .12), (.052, .165), (.040, .205), (.016, .232), (-.004, .236), (-.026, .220), (-.046, .175), (-.046, .12), (-.036, .05), (-.040, -.01)]
    R_ = np.array([[1, 0, 0], [0, 0, 1], [0, -1, 0]], float); s = join([slab([(x * 1.0, -z * .975) for x, z in o], .016, .003, "leather", "none").move(R_).move(None, (X, .0180, 0)), slab([(x * 1.02, -z * .96) for x, z in ((-.034, -.046), (0, -.062), (.034, -.046), (.040, -.01), (.037, .022), (-.037, .022), (-.040, -.01))], .024, .003, "leather", "none").move(R_).move(None, (X, .0122, 0)), slab([(x * 1.06, -z) for x, z in ((.044, .085), (.050, .12), (.050, .165), (.040, .200), (.016, .226), (-.004, .230), (-.026, .214), (-.044, .175), (-.044, .12), (-.038, .085))], .014, .003, "leather", "none").move(R_).move(None, (X, .0072, 0))]); e = slab([(x * .97, -z * .96) for x, z in ((-.034, -.040), (.032, -.042), (.038, .02), (.049, .150), (.028, .218), (-.012, .226), (-.044, .160), (-.036, .04))], .024, .003, "leather", "none").move(R_).move(None, (X, .0130, 0))
    for q in (s, e): z = q.P[:, 2]; hi = (q.P[:, 1] > .020) & (z < .025); q.P[:, 1] += np.where(hi, .022 * smooth(.025, -.02, z), 0)
    for q in (s, e): q.ao[:] = .30; q.J, q.W = weigh(q.P, None, table=tab)
    return [b, Swap(s, e, Solid(e, 1, .6))]
def rolls(X, y0, y1, turns, seg=9):
    n = int(turns * seg) + 1; t = np.linspace(0, 1, n); a = t * turns * 2 * np.pi; y = y0 + (y1 - y0) * t; r = np.interp(y, [.13, .22, .33, .45], [.047, .056, .069, .068]) * 1.03; o = np.stack([np.sin(a), 0 * a, np.cos(a)], 1); mid = np.stack([0 * a + X, y + .004 * np.sin(a * .73 + 1), -.014 - .012 * np.sin((y - .13) / .3 * np.pi)], 1); up = np.array([0, 1., 0]); w = (y1 - y0) / turns * .62
    P = np.stack([mid + o * (r + .0075)[:, None] - up * w, mid + o * (r + .0005)[:, None] + up * w], 1).reshape(-1, 3); N = unit(np.stack([o - up * .55, o + up * .30], 1)).reshape(-1, 3); L = a * .062; F = np.array([f for i in range(n - 1) for f in ((2 * i, 2 * i + 2, 2 * i + 1), (2 * i + 1, 2 * i + 2, 2 * i + 3))]); x = P[F]
    if (np.cross(x[:, 1] - x[:, 0], x[:, 2] - x[:, 0]) * N[F[:, 0]]).sum() < 0: F = F[:, ::-1]
    m = Mesh(P, F, np.stack([np.tile([0, .05], n), np.repeat(L, 2)], 1), N, "linen", "clothC", np.tile([.35, 0], n)); m.ao[:] = np.tile([1, .62], n); return m.bind(15)
def wraps(y0=.135, y1=.44):
    Q, w, r = CLOTH["trouser-a"]; t = np.linspace(0, 1, 120); turns = 8.5; a = t * turns * 2 * np.pi; y = y0 + (y1 - y0) * t; rad = np.interp(y, [.13, .22, .33, .45], [.047, .056, .069, .068]); X = .092
    C = np.stack([X + np.sin(a) * rad, y, np.cos(a) * rad * 1.05 - .014 - .012 * np.sin((y - .13) / .3 * np.pi)], 1); N = np.stack([np.sin(a), .07 + .05 * np.sin(a * .73 + 1), np.cos(a)], 1); m = strip(C, .050, .006, "wool", "clothC", normal=None, wear=.5) if False else strip(C, .052, .0045, "linen", "clothC", normal=N, wear=.35); return Swap(m.bind(15), rolls(X, y0, y1, turns, 7), free(ringed((.092, .44, -.018), (.092, .135, -.012), .074, .055, 24, 10), True, 26, 20, "linen", "clothC", None, lambda P, A: np.eye(24)[np.full(len(P), 15)], hem=(False, False)))
def greave():
    X = .092; u = np.linspace(-1.95, 1.95, 13); Q = []
    for t in np.linspace(0, 1, 9): y = .47 - .345 * t; r = np.interp(y, [.12, .22, .33, .47], [.054, .063, .075, .070]); ridge = .010 * np.exp(-(u / .18) ** 2); Q.append(np.stack([X + np.sin(u) * r, np.full(13, y) + .02 * np.cos(u * .8) * (t == 0), np.cos(u) * (r + ridge) * 1.06 - .012 - .012 * np.sin((y - .13) / .3 * np.pi)], 1))
    m = sheetshell(np.array(Q), .003, wrap=False).bind(15); k = sheetshell(np.array([[(X + np.sin(a) * .060 * w, .515 + dy, .008 + np.cos(a) * .072 * w) for a in np.linspace(-1.3, 1.3, 9)] for dy, w in ((.05, .80), (.03, 1.0), (0, 1.12), (-.03, 1.02), (-.05, .85))]), .003, wrap=False).bind(15); k.J[:, 1] = 14; k.W[:, 0] = .5; k.W[:, 1] = .5
    st = [tube([(X + np.sin(a) * .072, y, np.cos(a) * .074 - .02) for a in np.linspace(1.7, 4.58, 9)], .006, 4, "leather", "leather", flat=2.2, up=(0, 1, 0), cap=False).bind(15) for y in (.22, .38)]; return Solid(join([m, k] + st), .36, .14)
def pauldron(mat="steel", tint="metal", lames=3, size=1.0):
    P = []; ax = unit(EL - SH); f = np.array([0, 0, 1.]); up = unit(np.array([R2, R2, 0]))
    for i in range(lames):
        c = SH + ax * (-.012 + .040 * i); r = (.088 - .006 * i) * size; u = np.linspace(-1.55, 1.55, 11); Q = []
        for t in np.linspace(0, 1, 5): e = (.95 - .95 * t) if i == 0 else (.18 * (1 - t)); L = (-.052 + .075 * t) if i == 0 else (.012 + .036 * t); rr = r * np.cos(e * (1.25 if i == 0 else .6)); Q.append(c + ax * L + rr * (up * np.cos(u)[:, None] + f * np.sin(u)[:, None]))
        m = sheetshell(np.array(Q), .003, mat, tint, wrap=False); m.bind(7); w = [.30, .70, .92][min(i, 2)]; m.J[:, 1] = 6; m.W[:, 0] = w; m.W[:, 1] = 1 - w; P.append(m)
        for a in (-1.2, 0, 1.2): q = c + ax * ((.018 if i == 0 else .045)) + (r + .003) * (up * np.cos(a) + f * np.sin(a)); b = ball(q, .0045, n=5, half=True, up=up * np.cos(a) + f * np.sin(a), tint="metal", wear=.8); b.bind(7); b.J[:, 1] = 6; b.W[:, 0] = w; b.W[:, 1] = 1 - w; P.append(b)
    return Solid(join(P), .34, .12)
def cowl():
    H = mantle_(hood()); Q = H[int(.56 * len(H)):].copy(); top = Q[0].copy(); c = top.mean(0); roll = np.stack([c + (top - c) * [.80, 1, .80] + [0, .010, 0], c + (top - c) * [.95, 1, .95] + [0, .026, 0]]); return free(np.concatenate([roll, Q]), True, 36, 13, "wool", "clothB", [3, 4, 6, 10, 7, 11], thick=.006, hem=(False, True))
def hooded(mat="wool", tint="clothB", pad=.013):
    def tab(P, A): B = np.zeros_like(A); t = smooth(1.60, 1.48, P[:, 1]); s = smooth(-.12, .12, P[:, 0]) ; q = smooth(1.46, 1.40, P[:, 1]) * .3; a = smooth(.165, .235, np.abs(P[:, 0])) * .75 * t; B[:, 5] = 1 - t; B[:, 3] = t * (1 - q) * (1 - a); B[:, 6] = t * q * s * (1 - a); B[:, 10] = t * q * (1 - s) * (1 - a); B[:, 7] = a * (P[:, 0] > 0); B[:, 11] = a * (P[:, 0] < 0); return B
    Q_ = mantle_(hood(pad=pad))
    return free(Q_, True, 36, 38, mat, tint, None, tab, hem=(True, True), thick=.007)
def coif(face=.62):
    H = hood(); u = np.arange(H.shape[1]) / H.shape[1] * 2 * np.pi; v = np.linspace(0, 1, 30)[:, None]; Q = []
    a = np.abs(np.angle(np.exp(1j * u)))
    def tab(P, A): B = np.zeros_like(A); t = smooth(1.60, 1.47, P[:, 1]); B[:, 5] = 1 - t; B[:, 3] = t; return B
    e = np.radians(89 * (1 - v) + (-34) * v); k = skull(np.broadcast_to(u, (30, len(u))), e, .010); low = np.interp(a, [0, .5, .75, np.pi], [np.radians(20), np.radians(12), np.radians(-36), np.radians(-36)]); e = np.radians(89) * (1 - v) + low[None] * v; Q = skull(np.broadcast_to(u, e.shape), e, .010)
    return free(Q, True, 28, 13, "mail", "metal", None, tab, hem=(False, True), thick=.004)

def visor(mat, tint, bottom=1.516, tilt=0.0, keel=.010, hole=(.0225, .0115), trim=None, jag=0.0, top=1.668):
    def form(a, y): zf = np.interp(y, [1.50, 1.56, 1.60, 1.64, 1.67], [.142, .160, .163, .150, .143]); rx = np.interp(y, [1.50, 1.56, 1.60, 1.64, 1.67], [.076, .089, .101, .104, .101]); return np.stack([rx * np.sin(a), y, .004 + (zf - .004) * np.clip(np.cos(a), 0, 1) ** .85 + keel * np.exp(-(a / .15) ** 2) * smooth(1.668, 1.64, y)], -1)
    def sheet(A, Yt, deep, fine):
        a, t = np.meshgrid(A, Yt); low = bottom + .034 * np.abs(a / 1.5) ** 2 + jag * np.abs(np.sin(a * 5.2)); y = top + (low - top) * t if fine else np.where(t == 1, low, top + (1.516 - top) * t); 
        if not fine: y = np.maximum(y, low); y = y + tilt * (np.abs(form(a, y)[..., 0]) - .033) * ((t > .1) & (t < .5))
        P = form(a, y).reshape(-1, 3); n = len(A); F = np.array([f for j in range(len(Yt) - 1) for i in range(n - 1) for f in ((j * n + i, (j + 1) * n + i, (j + 1) * n + i + 1), (j * n + i, (j + 1) * n + i + 1, j * n + i + 1))]); c = np.array([(a_ + 0, .5) for a_ in (0,)])
        ex = lambda Q: (np.abs(Q[:, 0]) - .033) / hole[0]; ey = lambda Q: (Q[:, 1] - 1.627 - tilt * (np.abs(Q[:, 0]) - .033)) / hole[1]
        if fine:
            q = P[F].reshape(-1, 2, 3, 3).mean((1, 2)); keep = (np.hypot(ex(q), ey(q)) > .92); F = F.reshape(-1, 2, 3)[keep].reshape(-1, 3); r = np.hypot(ex(P), ey(P)); used = np.zeros(len(P), bool); used[F] = 1; k = used & (r < 1.18)
            g = np.maximum(r[k], .3); X = np.sign(P[k, 0]) * (.033 + ex(P[k]) / g * hole[0]); Y = 1.627 + ey(P[k]) / g * hole[1] + tilt * (np.abs(X) - .033); s = np.clip(X / np.interp(Y, [1.50, 1.56, 1.60, 1.64, 1.67], [.076, .089, .101, .104, .101]), -1, 1); P[k] = form(np.arcsin(s), Y)
        else: F = np.array([f for j in range(len(Yt) - 1) for i in range(n - 1) if not (j == 1 and .1 < abs((A[i] + A[i + 1]) / 2) < .6) for f in ((j * n + i, (j + 1) * n + i, (j + 1) * n + i + 1), (j * n + i, (j + 1) * n + i + 1, j * n + i + 1))])
        if not fine:
            for i in [i for i in range(n - 1) if .1 < abs((A[i] + A[i + 1]) / 2) < .6]:
                for u, w in ((i, i + 1), (i + 1, i)):
                    for r0, r1 in ((1, 2), (2, 1)): e = len(P); P = np.concatenate([P, [P[r0 * n + u] * .68 + P[r0 * n + w] * .32, P[r0 * n + u] * .5 + P[r1 * n + u] * .5]]); q = [r0 * n + u, e, e + 1]; q = q if np.cross(P[q[1]] - P[q[0]], P[q[2]] - P[q[0]])[2] * np.cross(P[F[0][1]] - P[F[0][0]], P[F[0][2]] - P[F[0][0]])[2] > 0 else q[::-1]; F = np.concatenate([F, [q]])
            a = np.concatenate([a.ravel(), np.arctan2(P[a.size:, 0], P[a.size:, 2])])
        x = P[F]; nn = np.cross(x[:, 1] - x[:, 0], x[:, 2] - x[:, 0]); F = F[:, ::-1] if (nn[:, 2]).sum() < 0 else F; m = Mesh(P, F, np.stack([a.ravel() * .1, P[:, 1]], 1), None, mat, tint, .15, crease=60); return m
    f = sheet(np.linspace(-1.62, 1.62, 49), np.linspace(0, 1, 23), 0, True); rings = []
    for s in (-1, 1):
        w = np.arange(17) / 16 * 2 * np.pi; X = s * (.033 + np.cos(w) * hole[0]); Y = 1.627 + np.sin(w) * hole[1] + tilt * (np.abs(X) - .033); rings.append(tube(form(np.arcsin(np.clip(X / .1035, -1, 1)), Y) + [0, 0, .0008], .0030, 5, trim or mat, tint, cap=False, crease=80, wear=.7))
    e = np.linspace(-1.5, 1.5, 25); rings.append(tube(form(e, bottom + .034 * np.abs(e / 1.5) ** 2 + jag * np.abs(np.sin(e * 5.2))), .0032, 5, trim or mat, tint, cap=False, crease=80, wear=.7)); t = np.linspace(1.660, bottom + .004, 9); rings.append(strip(form(0 * t, t) + [0, 0, .001], .013, .0035, trim or mat, tint, normal=(0, .1, 1)))
    dots = [ball(form(np.array(s * a), np.array(y)) + [0, 0, 0], .0042, trim or mat, 5, True, up=(s * a, 0, 1), tint=tint, wear=.5) for s in (-1, 1) for a, y in ((1.25, 1.655), (1.25, 1.60), (.95, 1.66))]
    c = sheet(np.array([-1.5, -.95, -.57, -.12, .12, .57, .95, 1.5]), (np.array([1.668, 1.640, 1.614, 1.575, 1.516]) - 1.668) / (1.516 - 1.668), 0, False); return Swap(join([f, *rings, *dots]), c, Solid(c, 1, 1))
def low(m, make):
    def small(brow, pad, nu, nv, shape=None, *k): q = dome(brow, pad + .003, 12, 4, shape, *k[:2]); a = q.P[q.F]; keep = ((a.mean(1) - CROWN) * np.cross(a[:, 1] - a[:, 0], a[:, 2] - a[:, 0])).sum(1); q.F = q.F[keep > 0] if (keep > 0).sum() > (keep < 0).sum() else q.F[keep < 0]; return q
    c = make(small); return Swap(m, c, Solid(c, 1, .7))
def H(i):
    if i == 0: return [Solid(join([dome(browline, .016, 30, 9, cone(.045)), nasal(), strip(ringpath(6, .021, 30), .026, .003), *rivets(ringpath(6, .024, 14)[:-1])])), curtain(None, 1.05, 2 * np.pi - 1.05, .20, -4)]
    if i == 1:
        n = 34; u = np.arange(n) / n * 2 * np.pi; d = dome(lambda u: np.full_like(u, np.radians(10)), .018, n, 8, lambda Q, u, v: Q + np.array([0, 1, 0]) * (.012 * (1 - v))[..., None]); b = skull(u, np.full(n, np.radians(10)), .019); o = unit((b - CROWN) * [1, 0, 1]); Q = np.stack([b + o * w - np.array([0, 1, 0]) * (w * .42 + (np.cos(u)[:, None] ** 2) * w * .10) for w in np.linspace(0, .068, 5)])
        return [Solid(join([d, sheetshell(Q, .003), strip(ringpath(13, .020, 30), .016, .0025), *rivets(ringpath(13, .022, 12)[:-1])]))]
    if i == 2: return [Solid(join([dome(browline, .015, 30, 9, cone(.028), "iron"), strip(ringpath(7, .019, 30), .032, .0035), *[strip(meridian(a, 8, 88, .021), .026, .003) for a in np.arange(4) * np.pi / 2 + .0], nasal(1.600, .020), *[plate(s * .62, s * 1.75, 2, -40, .020, shape=lambda v: 1 - .35 * v) for s in (-1, 1)], *rivets(ringpath(7, .023, 16)[:-1])]))]
    if i == 3: return [Solid(join([dome(lambda u: browline(u, 10, -14, -34), .017, 32, 11, lambda Q, u, v: Q + np.array([0, 1, 0]) * (.016 * np.exp(-(np.sin(u) / .13) ** 2) * np.sin(np.pi * np.clip(v * 1.1, 0, 1)))[..., None] + np.stack([0 * v * u, 0 * v * u, -np.clip(-np.cos(u), 0, 1) * smooth(.72, 1, v) * .034], -1)), strip(ringpath(lambda u: browline(u, 11, -12, -30), .021, 30), .015, .003, "brass"), *[plate(s * .74, s * 1.60, -2, -42, .017, shape=lambda v: 1 - .42 * v ** 2) for s in (-1, 1)]]))]
    if i == 4: return [Solid(join([dome(lambda u: browline(u, 12, 4, -12), .020, 14, 6, lambda Q, u, v: Q - np.array([0, 1, 0]) * (.018 * (1 - v) ** 3)[..., None], "iron"), strip(ringpath(12, .025, 14), .044, .005, "iron"), strip(meridian(0, 14, 88, .026), .045, .005, "iron"), strip(meridian(np.pi, -10, 88, .026), .045, .005, "iron"), nasal(1.606, .034), *[plate(s * .55, s * 1.7, 6, -36, .024, .004, lambda v: 1 - .22 * v, 5, 4, "iron") for s in (-1, 1)], *rivets(ringpath(12, .031, 9)[:-1], .007, "iron")]))]
    if i == 5: return [Solid(join([dome(lambda u: browline(u, 14, 10, -8), .013, 24, 8, None, "leather", "leather", .004), strip(ringpath(14, .018, 24), .024, .003, "iron"), strip(meridian(0, 14, 172, .018, 13), .022, .003, "iron"), *rivets(ringpath(14, .021, 10)[:-1], .005, "iron")]))]
    if i == 6: return [Solid(join([dome(lambda u: browline(u, 10, -4, -20), .018, 30, 9, lambda Q, u, v: Q + np.array([0, 1, 0]) * (.008 * (1 - v))[..., None]), strip(ringpath(9, .024, 30), .036, .004, "brass"), strip(meridian(0, 10, 170, .023, 13), .030, .004, "brass"), strip([(s, 1.632 + .024 * np.sin(a), .128 + .010 * np.cos(a * .5)) for a, s in [(t, -.036 + .030 * -np.cos(t)) for t in np.linspace(0, 2 * np.pi, 13)]], .010, .004, normal=(0, 0, 1)), strip([(s, 1.632 + .024 * np.sin(a), .128 + .010 * np.cos(a * .5)) for a, s in [(t, .036 + .030 * -np.cos(t)) for t in np.linspace(0, 2 * np.pi, 13)]], .010, .004, normal=(0, 0, 1)), nasal(1.598, .018)])), curtain(None, .75, 2 * np.pi - .75, .19, -2)]
    if i == 7: return [Solid(join([dome(lambda u: browline(u, 12, -10, -30), .015, 32, 11, lambda Q, u, v: Q + np.stack([0 * u * v, .050 * np.clip(1 - v, 0, 1) ** 1.6 + 0 * u, -.030 * np.clip(1 - v, 0, 1) ** 1.6 + 0 * u], -1) + np.array([0, 1, 0]) * (.012 * np.exp(-(np.sin(u) / .10) ** 2) * (np.cos(u) > 0) * v)[..., None]), *[plate(s * .80, s * 1.50, 0, -44, .013, shape=lambda v: np.clip(1.05 - v ** 1.6, .06, 1)) for s in (-1, 1)], strip(ringpath(lambda u: browline(u, 13, -8, -27), .018, 32), .010, .0025, "brass")]))]
    if i == 8: return [coif()]
    if i == 9: return [hooded()]
    if i == 10: return [Solid(join([dome(lambda u: browline(u, 11, -16, -30), .010, 24, 8, None, "linen", "clothC", .003), *[tube([skull(np.array([s * 1.45]), np.array([np.radians(-14)]), .011)[0], skull(np.array([s * .9]), np.array([np.radians(-48)]), .010)[0]], .004, 4, "linen", "clothC") for s in (-1, 1)]]))]
    if i == 11: return [Solid(join([dome(lambda u: browline(u, 16, 0, -20), .022, 24, 7, lambda Q, u, v: Q + np.array([0, 1, 0]) * (.02 * (1 - v))[..., None], "leather", "leather", .006), tube(np.concatenate([q := ringpath(lambda u: browline(u, 12, 0, -20), .026, 22), q[:1]]), .021, 7, "fur", "hair", cap=False, up=(0, 1, 0), crease=80)]))]
    if i == 13: return [Solid(join([dome(browline, .016, 30, 9, cone(.050)), nasal(1.600, .026), strip(ringpath(6, .021, 30), .022, .003, "iron"), *[strip(meridian(a, 8, 86, .020), .016, .0025, "iron") for a in (0, np.pi / 2, np.pi, -np.pi / 2)], *rivets(ringpath(6, .024, 14)[:-1])])), curtain(None, .80, 2 * np.pi - .80, .22, -3), curtain(None, -1.0, 1.0, .20, -9, 20, 10, flare=.004)]
    if i == 14: return [low(join([dome(lambda u: browline(u, 12, -14, -42), .018, 32, 11, cone(.022)), strip(ringpath(lambda u: browline(u, 13, -2, -12), .023, 30), .020, .003), strip(meridian(0, 14, 172, .022, 13), .018, .008)]), lambda dome_: dome_(lambda u: browline(u, 12, -14, -42), .018, 32, 11, cone(.022))), visor("steel", "metal"), curtain(None, 1.0, 2 * np.pi - 1.0, .17, -20)]
    if i == 15: return [low(join([dome(lambda u: browline(u, 12, -12, -34), .019, 30, 10, lambda Q, u, v: Q + np.array([0, 1, 0]) * (.008 * (1 - v))[..., None]), strip(ringpath(lambda u: browline(u, 13, 0, -10), .025, 30), .030, .004, "brass"), strip(meridian(0, 14, 172, .023, 13), .026, .006, "brass")]), lambda dome_: dome_(lambda u: browline(u, 12, -12, -34), .019, 30, 10, lambda Q, u, v: Q + np.array([0, 1, 0]) * (.008 * (1 - v))[..., None])), visor("steel", "metal", 1.578, 0, .014, (.0235, .0135), "brass"), curtain(None, .95, 2 * np.pi - .95, .115, -14, flare=.018)]
    if i == 16: return [low(join([dome(lambda u: browline(u, 13, -8, -28), .020, 14, 7, cone(.018), "iron"), strip(ringpath(lambda u: browline(u, 14, 0, -10), .025, 16), .032, .005, "iron"), strip(meridian(0, 14, 172, .024, 9), .030, .006, "iron"), *rivets(ringpath(13, .031, 9)[:-1], .007, "iron")]), lambda dome_: dome_(lambda u: browline(u, 13, -8, -28), .020, 14, 7, cone(.018), "iron")), visor("iron", "metal", 1.560, .30, .006, (.0215, .0120), None, .012)]
    if i == 17: return [low(join([dome(lambda u: browline(u, 12, -14, -40), .016, 32, 11, lambda Q, u, v: Q + np.stack([0 * u * v, .050 * np.clip(1 - v, 0, 1) ** 1.6 + 0 * u, -.030 * np.clip(1 - v, 0, 1) ** 1.6 + 0 * u], -1)), strip(ringpath(lambda u: browline(u, 13, -2, -16), .020, 32), .010, .0025, "brass")]), lambda dome_: dome_(lambda u: browline(u, 12, -14, -40), .016, 32, 11, lambda Q, u, v: Q + np.stack([0 * u * v, .050 * np.clip(1 - v, 0, 1) ** 1.6 + 0 * u, -.030 * np.clip(1 - v, 0, 1) ** 1.6 + 0 * u], -1))), visor("steel", "metal", 1.528, .28, .012, (.0225, .0100), "brass")]
    if i == 12:
        b = H(3)[0].m; rng = np.random.default_rng(6); q = meridian(0, 40, 178, .034, 12); C = [strip([p, p + unit(p - CROWN) * .045 + d * .012, p + unit(p - CROWN) * .075 + np.array([0, -.004, -.05]) + d * .02], [.030, .034, .012], .001, "hair", "device", normal=(1, 0, .2), wear=0) for p in resample(q[:, None], np.linspace(0, 1, 26), [0], False)[:, 0] for d in (rng.normal(size=3) * [1, .3, .3],)]
        for c in C: c.at[:] = 1; c.UV = np.array(HAIR["long01"][:2]) + np.array(HAIR["long01"][2:]) * (np.array([.12, .30]) + np.stack([c.UV[:, 0] / .036 * .16, c.UV[:, 1] / .13 * .55], 1))
        return [Solid(join([b, strip(q, .012, .006, "brass")])), Fixed(strands(join(C), (500, 200, 60)))]

def neckring(people): return None
def bodyuv(rect, x0, y0, w, h): return lambda U: np.stack([rect[0] + (U[:, 0] - x0) / w * rect[2], rect[1] + ((1 - U[:, 1]) - y0) / h * rect[3]], 1)
SKUV = bodyuv(SKIN[0], .635, .18, .365, .68)

HEADS = 10
BEARDS = {"viking": "bodyparts05/clothes/rehmanpolanski_beard_viking/beardviking.obj", "sigmund": "bodyparts05/clothes/grinsegold_beard_sigmund_wip/beard_sigmund.obj", "stache": "bodyparts05/clothes/rehmanpolanski_moustache_viking/moustacheviking.obj", "scruffy": "bodyparts05/clothes/wdg_scruffy_beard/scruffy_beard.obj"}
def carded(path, v, people, rect, joint=5, warp=None):
    _, vt, F, U = obj(PACK + "/" + path); mh = [f for f in os.listdir(os.path.dirname(PACK + "/" + path)) if f.endswith(".mhclo")][0]
    p, _, _ = clothes(os.path.dirname(PACK + "/" + path) + "/" + mh, v); s = 1.76 / 17 * BUILDS[people][6]; p = (p - heads(v)[5]) * s + rest(people)[5]; idx = {}; P, T, G = [], [], []
    for f, u in zip(F, U):
        c = []
        for a, b in zip(f, u):
            if (a, b) not in idx: idx[(a, b)] = len(P); P.append(p[a]); T.append(vt[b])
            c.append(idx[(a, b)])
        G.append(c[:3]); 
        if len(c) == 4: G.append((c[0], c[2], c[3]))
    T = np.clip(np.array(T), 0, 1); m = Mesh(P, G, np.stack([rect[0] + T[:, 0] * rect[2], rect[1] + (1 - T[:, 1]) * rect[3]], 1), None, "hair", "hair", crease=80); m.at[:] = 1; return m.bind(joint)
ALPHA = {}
def alphas():
    if not ALPHA:
        a = np.load(HOME + "/work/atlas-hairs.npz")["C"][1024:1712, :, 3].astype(np.float32) / 255
        for r in (1, 2): a = (a + np.roll(a, r, 0) + np.roll(a, -r, 0) + np.roll(a, r, 1) + np.roll(a, -r, 1)) / 5
        ALPHA["a"] = a
    return ALPHA["a"]
def alphaat(U): a = alphas(); x = np.clip((U[:, 0] * ATLAS).astype(int), 0, ATLAS - 1); y = np.clip((U[:, 1] * ATLAS).astype(int) - 1024, 0, a.shape[0] - 1); return a[y, x]
def trim(m, split, cut=.40):
    P, U, N, F = m.P, m.UV, m.N, m.F; extra = {k: getattr(m, k) for k in ("ao", "wear")}
    V = np.column_stack([P, U, N]); 
    for _ in range(split):
        E = {}; V = list(V); G = []
        def mid(a, b):
            k = (min(a, b), max(a, b))
            if k not in E: E[k] = len(V); V.append((V[a] + V[b]) / 2)
            return E[k]
        for a, b, c in F: x, y, z = mid(a, b), mid(b, c), mid(c, a); G += [(a, x, z), (x, b, y), (z, y, c), (x, y, z)]
        F = np.array(G); V = np.array(V)
    A = alphaat(V[:, 3:5]) - cut; V = list(V); E = {}; G = []
    def edge(a, b):
        k = (min(a, b), max(a, b))
        if k not in E: t = A[a] / (A[a] - A[b]); E[k] = len(V); V.append(V[a] + (V[b] - V[a]) * t)
        return E[k]
    for f in F:
        q = []
        for i in range(3):
            a, b = f[i], f[(i + 1) % 3]
            if A[a] > 0: q.append(a)
            if (A[a] > 0) != (A[b] > 0): q.append(edge(a, b))
        for i in range(1, len(q) - 1): G.append((q[0], q[i], q[i + 1]))
    if not G: return None
    V = np.array(V); G = np.array(G); u, inv = np.unique(G, return_inverse=True); V = V[u]; r = Mesh(V[:, :3], inv.reshape(-1, 3), V[:, 3:5], unit(V[:, 5:8]), "hair", "hair"); r.at[:] = 1
    I, _ = near(r.P, m.P, 1); 
    for k in ("J", "W", "loose", "ao", "wear", "thin", "mat", "tint"): setattr(r, k, getattr(m, k)[I[:, 0]].copy())
    return r
def eyeflat(eye, s, n, off=0):
    out = []
    for cx, cy in ((180.5, 75.5), (74.5, 182)):
        c = np.array([EYES[0][0] + cx * PX, EYES[0][1] + cy * PX]); d = np.linalg.norm(eye.UV - c, axis=1); i = d.argmin(); p = eye.P[i]; f = unit(np.array([.16 * np.sign(p[0]), -.04, 1.])); r = unit(np.cross([0, 1., 0], f)); u = np.cross(f, r); q = d < 40 * PX
        L = np.stack([(eye.P[q] - p) @ r, (eye.P[q] - p) @ u], 1); A = np.linalg.lstsq(L, eye.UV[q] - eye.UV[i], rcond=None)[0]; t = np.arange(n) / n * 2 * np.pi; sd = -np.sign(p[0]) if off else 1; x, y = np.cos(t) * (.0122 if off else .0140) * s, np.sin(t) * (.0054 if off else .0062) * s + .0004 * s
        P = p + x[:, None] * r + y[:, None] * u + f * ((.0022 + off) * s - (x * x + y * y)[:, None] / (.034 * s)); m = Mesh(P, [(0, k, k + 1) for k in range(1, n - 1)], eye.UV[i] + np.stack([x, y], 1) @ A, unit(f + (P - p) / (.03 * s)), "eye", "none").bind(5); m.at[:] = 1; m.ao = np.where(y > .002 * s, .22, .62); out.append(m)
    return join(out)
def strands(m, counts, clear=None):
    def go(split, n):
        t = trim(m, split); k = counts.index(n); t = None if t is None else decimate(t, n)
        if t is not None and clear and k: t.P = clear(t.P, (.009, .013)[k - 1], .021)
        return t
    return [go(1, counts[0]), go(0 if len(m.F) > 500 else 1, counts[1]), go(0, counts[2])]
def shell(m, c, size, cols, rows, span, sheet, low=None, lift=0.0, ragged=.012, most=9.0, face=None):
    d = trim(m, 1, .30); t = BVHTree.FromPolygons([Vector(x) for x in d.P], [tuple(f) for f in d.F.tolist()]); c = np.array(c, float); NA, NT = 144, 90; a0, a1 = np.radians(span); whole = span[1] - span[0] >= 359; A = np.linspace(a0, a1, NA, endpoint=not whole); down = max(.02, c[1] - d.P[:, 1].min() + .01); bend = np.pi / 2 * .12 * size; full = bend + down; S = np.linspace(0, full, NT); R = np.full((NA, NT), np.nan)
    def ray(a, s):
        if s < bend: e = np.pi / 2 * (1 - s / bend); return c, np.array([np.sin(a) * np.cos(e), np.sin(e), np.cos(a) * np.cos(e)])
        return c - [0, s - bend, 0], np.array([np.sin(a), 0, np.cos(a)])
    for i, a in enumerate(A):
        for j, s in enumerate(S):
            o, v = ray(a, s); h = t.ray_cast(Vector(o + v * .5), Vector(-v), .5)
            if h[0] is not None: R[i, j] = .5 - h[3]
    if low is not None:
        for i, a in enumerate(A): R[i, [j for j, s in enumerate(S) if (s < bend) or c[1] - (s - bend) > low[1](abs(np.degrees(a))) or c[1] - (s - bend) < low[0]]] = np.nan
    ok = np.isfinite(R); first = np.full(NA, -1.0); last = np.full(NA, -1.0)
    for i in range(NA):
        k = np.where(ok[i])[0]
        if not len(k): continue
        g = np.split(k, np.where(np.diff(k) > 5)[0] + 1); g = max(g, key=len) if low is not None else g[0]
        if len(g) < 3: continue
        first[i], last[i] = g[0], g[-1]; x = np.arange(NT); R[i] = np.interp(x, g[ok[i][g]], R[i][g])
    good = first >= 0
    if good.sum() < 4: return None
    def median(v, n): w = np.stack([np.roll(v, k) for k in range(-n, n + 1)]) if whole else np.stack([v[np.clip(np.arange(len(v)) + k, 0, len(v) - 1)] for k in range(-n, n + 1)]); return np.nanmedian(w, 0)
    X = np.where(good[:, None], R, np.nan); X = np.minimum(np.nan_to_num(median(X, 3), nan=float(np.nanmean(X))), most); E = median(np.where(good, last, np.nan), 2); B = median(np.where(good, first, np.nan), 2); good = good & np.isfinite(E)
    if low is None: top = np.nanmedian(X[:, 0]); w = smooth(6, 0, np.arange(NT))[None]; X = X * (1 - w) + top * w; B[:] = 0; X = X + size * (.0032 * np.sin(A * 11 + 1.3)[:, None] + .0022 * np.sin(A[:, None] * 23 + np.arange(NT)[None] * .16)) * smooth(4, 16, np.arange(NT))[None]
    jump = [i for i in range(NA - (not whole)) if good[i] and good[(i + 1) % NA] and abs(E[(i + 1) % NA] - E[i]) > (NT * .16)]; keep = []
    for i in jump:
        if not keep or i - keep[-1] > 6: keep.append(i)
    cuts = keep; runs = []
    if whole: st = [((k + 1) % NA) for k in cuts] or [0]; runs = [[(s_ + q) % NA for q in range(((st[(n + 1) % len(st)] - s_) % NA) or NA)] for n, s_ in enumerate(st)]
    else: e_ = [-1] + cuts + [NA - 1]; runs = [list(range(a + 1, b + 1)) for a, b in zip(e_[:-1], e_[1:])]
    out = []; x0, y0, w0, h0 = sheet
    for r in runs:
        r = [i for i in r if good[i]]
        if len(r) < 4: continue
        close = whole and len(runs) == 1; n = max(2, round(cols * len(r) / NA)); q = np.linspace(0, len(r) - (0 if close else 1), n + 1); P, U = [], []
        long = np.nanmax(E[r]) / NT * full; rw = max(2, round(rows * min(1, .35 + .65 * long / full))) if low is None else rows
        for k, f in enumerate(q):
            i = r[int(f) % len(r)]; rag = abs(np.sin(k * 12.9898 + cols) * 43758.5453) % 1; e = max(B[i] + 2, E[i] - ragged * (.2 + 2.0 * rag * (k % 2 == 0)) / full * NT); ts = np.linspace(0, 1, rw + 1) ** ((.9 + .9 * smooth(.16, .34, long / size)) if low is None else 1)
            for z, tt in enumerate(ts):
                j = B[i] + (e - B[i]) * tt; o, v = ray(A[i], j / (NT - 1) * full); rr = np.interp(j, np.arange(NT), X[i]) * min(1.12, 1 / np.cos(np.pi * (1 if whole else abs(a1 - a0) / 6.2832) / max(n * NA / len(r), 4)) ** .8) + lift - ((.010 if rw > 2 else .003) * size if z == rw else 0) - ((.006 if rw > 2 else .002) * size if low is not None and z == 0 else 0); near__ = face.ray_cast(Vector(o + v * .5), Vector(-v), .5) if face is not None else (None,); rr = max(rr, .5 - near__[3] + (.002 if z in (0, rw) and low is not None and z == 0 else .007) * size) if near__[0] is not None else rr; P.append(o + v * rr); U.append((x0 + w0 * abs(((i / NA * 4) % 2) - 1), y0 + h0 * min(1, j / (NT - 1) * (full / .42) if low is None else tt)))
        P, U = np.array(P), np.array(U); T = []; g = rw + 1; rim = np.zeros(len(P)); high = P[:, 1].reshape(n + 1, g)
        if low is None: rim.reshape(n + 1, g)[high[:, -1] > c[1] - .145 * size, -1] = 1
        else: rim.reshape(n + 1, g)[:, 0] = 1
        for k in range(n):
            for z in range(rw):
                a_, b_, c_, d_ = k * g + z, (k + 1) * g + z, k * g + z + 1, (k + 1) * g + z + 1
                if not (low is None and z == 0): T.append((a_, d_, b_))
                T.append((a_, c_, d_))
        T = np.array(T); x = P[T]; fn = np.cross(x[:, 1] - x[:, 0], x[:, 2] - x[:, 0]); mid = x.mean(1) - np.array([c[0], 0, c[2]]); mid[:, 1] = np.maximum(mid[:, 1] - c[1], 0)
        if (fn * mid).sum() < 0: T = T[:, ::-1]; fn = -fn
        N = np.zeros_like(P); [np.add.at(N, T[:, k], fn) for k in range(3)]; key = np.unique(np.round(P * 2e4).astype(int), axis=0, return_inverse=True)[1].ravel(); G = np.zeros((key.max() + 1, 3)); np.add.at(G, key, N); N = unit(G[key]); o_ = P - (c + [0, .02 * size, 0]); o_[:, 1] *= .35; N = unit(N * .45 + unit(o_) * .55); s = m.pick(near(P, m.P, 1)[0][:, 0]); s.P, s.UV, s.N, s.F = P, U, N, T; s.at[:] = 1; depth = np.tile(np.linspace(0, 1, g), n + 1); s.ao = np.clip(.92 - .30 * depth ** 3, 0, 1); s.wear = np.maximum(rim, .62 * np.exp(-((P[:, 0] - .022 * size) / (.010 * size)) ** 2) * (P[:, 2] > c[2]) * (depth < .99) if low is None else 0) * 1.0; out.append(s)
    return join(out) if out else None
def sheetof(x, y, w, h): return (x / ATLAS, y / ATLAS, w / ATLAS, h / ATLAS)
LOCK, FUZZ = sheetof(1806, 1236, 116, 330), sheetof(1806, 1330, 116, 150)
def queue(m, k, nu, nv):
    P = m.P[np.unique(m.F)]; y = P[:, 1]; e = np.linspace(np.percentile(y, 97), np.percentile(y, 2), nv + 1); Q = []
    for j, h in enumerate(e):
        q = P[np.abs(y - h) < (e[0] - e[-1]) / nv * .6]; q = P[np.argsort(np.abs(y - h))[:12]] if len(q) < 12 else q; c = np.median(q, 0); w = np.clip(np.percentile(np.abs(q[:, [0, 2]] - c[[0, 2]]), 80, 0), .008, .028) * (1.15 if j < nv else .35); a = np.arange(nu + 1) / nu * 2 * np.pi; Q.append(np.stack([c[0] + np.sin(a) * w[0], np.full(nu + 1, h), c[2] + np.cos(a) * w[1]], 1))
    Q = np.array(Q); Q[0, :, 2] += .022; x, y0, w, h = LOCK; U = np.stack(np.broadcast_arrays(x + w * np.abs(np.arange(nu + 1) / nu * 2 - 1)[None], y0 + h * np.linspace(0, 1, nv + 1)[:, None]), -1).reshape(-1, 2); a = np.arange(nu + 1) / nu * 2 * np.pi; N = np.tile(np.stack([np.sin(a), 0 * a, np.cos(a)], 1), (nv + 1, 1)); F = tri(nv + 1, nu + 1, False); P = Q.reshape(-1, 3); f = P[F]
    if (np.cross(f[:, 1] - f[:, 0], f[:, 2] - f[:, 0]) * N[F[:, 0]]).sum() < 0: F = F[:, ::-1]
    s = m.pick(near(P, m.P, 1)[0][:, 0]); s.P, s.UV, s.N, s.F = P, U, N, F; s.at[:] = 1; s.wear[:] = 0; s.ao[:] = .85; return s
def lowhair(m, e, size, kind):
    c = np.array(e, float) + np.array([0, .060, -.022]) * size; tail = None
    if kind == "tail":
        z = m.P[m.F][..., 2].mean(1); y = m.P[m.F][..., 1].mean(1); k = (z < c[2] - .108 * size) | (y < c[1] - .16 * size)
        if k.any(): tail = carve(m, k); m = carve(m, ~k)
    out = []
    for lv, (n, r, up) in enumerate(((20 if tail is not None else 22, 6 if tail is not None else 7, .004), (10 if kind == "long" else 8, 4 if kind == "long" else 3, .008))):
        s = shell(m, c, size, n, r, (-180, 180), LOCK, None, up * size, .012, .106 * size if kind == "tail" else 9.0)
        if s is None: return None
        out.append(join([s] + ([queue(tail, lv, (6, 3)[lv], (5, 2)[lv])] if tail is not None else [])))
    return out
MOUTH = {}
def lowbeard(m, mouth, size, face=None):
    c = np.array([0, mouth[1] + .045 * size, mouth[2] - .070 * size]); out = []; top = lambda a: mouth[1] + (-.006 + .075 * smooth(24, 62, a)) * size
    for lv, (n, r, up) in enumerate(((14, 4, .002), (6, 2, .004))):
        a = shell(m, c, size, n, r, (-105, 105), FUZZ, (-9, top), up * size, .010, 9.0, face); b = shell(m, c, size, 6, 2, (-45, 45), FUZZ, (mouth[1] - .002 * size, lambda a: mouth[1] + .034 * size), .0035 * size, .004, 9.0, face) if not lv else None
        q = [x for x in (a, b) if x is not None]; q = q or [decimate(trim(m, 0), (50, 14)[lv])]; out.append(join(q))
    return out
def head(people, k):
    v, age = person(people, k); J = heads(v); s = 1.76 / 17 * BUILDS[people][6]; p = fit(v, people); H5 = (v - J[5]) * s + rest(people)[5]
    HW = BW[:, 5]; NW = BW[:, 4]; men = MEN; keepv = (HW + NW > .30) | ((men[:, 1] > 1.37) & (np.abs(men[:, 0]) < .165) & (BW[:, [7, 8, 11, 12]].sum(1) < .2)); keepv &= ~((np.abs(men[:, 0]) > .092) & (men[:, 1] < 1.51)) & ~((men[:, 2] < -.085) & (men[:, 1] < 1.45)) & (men[:, 1] > 1.395)
    m = bodypiece(p, lambda f: all(keepv[i] for i in f), SKUV); x_ = men[m.src]; m.P = m.P - m.N * (.021 * np.maximum(smooth(.075, .115, np.abs(x_[:, 0])), smooth(1.465, 1.42, x_[:, 1])) * (x_[:, 1] < 1.50))[:, None]
    j0 = rig()[0]; lips = v[j0["joints"][j0["bones"]["oris05"]["head"]]].mean(0); MOUTH[(people, k)] = (lips - J[5]) * s + rest(people)[5]
    eyes = PACK + "/makehuman_system_assets/eyes/low-poly/"; ev, et, ef, eu = obj(eyes + "low-poly.obj"); e, _, _ = clothes(eyes + "low-poly.mhclo", v); e = (e - J[5]) * s + rest(people)[5]
    P, U, F, ix = [], [], [], {}
    for f, u in zip(ef, eu):
        c = []
        for a, b in zip(f, u):
            if (a, b) not in ix: ix[(a, b)] = len(P); P.append(e[a]); U.append(et[b])
            c.append(ix[(a, b)])
        F.append(c[:3]); 
        if len(c) == 4: F.append((c[0], c[2], c[3]))
    U = np.array(U); P = np.array(P); eye = Mesh(P, F, np.stack([EYES[0][0] + U[:, 0] * EYES[0][2], EYES[0][1] + (1 - U[:, 1]) * EYES[0][3]], 1), None, "eye", "none", crease=80).bind(5); eye.at[:] = 1; front = eye.P[eye.F].mean(1)[:, 2] > np.sort(P[:, 2])[len(P) // 2] - .004; eye.F = eye.F[front]
    extra = []
    if people == "orcs":
        for sd in (-1, 1):
            c = np.array([sd * (.021 + .002 * (k % 3)), 0, 0]); base_ = H5[j0["joints"][j0["bones"]["oris05"]["head"]]].mean(0); q = base_ + c + [0, -.004, -.004]; q[2] = H5[BV][np.argsort(np.linalg.norm(H5[BV][:, :2] - q[:2], axis=1))[:6]][:, 2].max() - .004; L = .016 + .010 * ((k * 7 + (sd > 0)) % 5) / 5
            extra.append(tube([q, q + [sd * .002, L * .6, .007], q + [sd * .001, L, .006]], [.0058, .0044, .0008], 6, "bone", crease=80, wear=.2).bind(5))
    b = None; kinds = {"orcs": [None] * 5, "goblins": [None] * 5, "clans": ["sigmund", "sigmund", None, "sigmund", "sigmund"], "men": ["sigmund", None, None, "sigmund", None], "elves": [None] * 5, "dwarves": ["sigmund"] * 5}[people][k % 5]
    if kinds:
        b = carded(BEARDS[kinds], v, people, HAIR[kinds])
        if people == "dwarves" or (people == "clans" and k % 3 == 0):
            c = b.P.mean(0); top = MOUTH[(people, k)][1] - .030 * BUILDS[people][6]; d = np.clip((top - b.P[:, 1]) / .06, 0, 3); long = {"dwarves": .115, "clans": .045}[people] * (1 + .25 * (k % 3)); b.P[:, 1] -= d * long * .8; b.P[:, 2] -= smooth(1.0, 2.6, d) * .012; b.P[:, 0] *= 1 + .10 * smooth(.8, 2.6, d); w = smooth(.7, 2.6, d) * .75; b.J[:, 1] = 3; b.W[:, 0] = 1 - w; b.W[:, 1] = w; b.loose[:] = w * .6
    if b is not None:
        lim = rest(people)[5][1] - .055 * BUILDS[people][6]; w = smooth(lim, lim - .05, b.P[:, 1]); tr_ = BVHTree.FromPolygons([Vector(x) for x in BODYSET[people]], [tuple(dict.fromkeys(f)) for f in BF[BW[BF][:, :, [2, 3, 4]].sum(2).mean(1) > .5].tolist()]) if people != "men" else bodytree("bib", [2, 3, 4])
        for i in np.where(w > .02)[0]:
            h = tr_.ray_cast(Vector((b.P[i, 0], b.P[i, 1], .6)), Vector((0, 0, -1.)), .8)
            if h[0] is not None: b.P[i, 2] = max(b.P[i, 2], h[0][2] + .040 * w[i] + .01)
    return m, eye, extra, b, age

A_ = lambda a, y: ("a", a, y)
RINGS = {1: [[("e", a, 72) for a in (0, 60, 120, 180)], [("e", a, 53) for a in (0, 45, 90, 135, 180)], [("e", a, 32) for a in (0, 30, 60, 90, 120, 150, 180)],
    [(0, .020), (.016, .019), (.034, .022), (.050, .016), A_(64, .016), A_(92, .022), A_(122, .025), A_(152, .025), A_(180, .025)],
    [(0, .002), (.011, .000), (.019, .001), (.031, .0085), (.045, .001), A_(66, -.002), A_(99, .010), A_(122, -.005), A_(152, -.005), A_(180, -.005)],
    [(0, -.020), (.010, -.020), (.019, -.012), (.031, -.010), (.043, -.010), A_(64, -.022), A_(99, -.018), A_(118, -.025), A_(150, -.030), A_(180, -.030)],
    [(0, -.044), (.012, -.046), (.020, -.044), (.038, -.040), A_(62, -.050), A_(95, -.042), A_(118, -.050), A_(150, -.055), A_(180, -.055)],
    [(0, -.0575), (.013, -.058), (.030, -.062), A_(60, -.074), A_(92, -.070), A_(150, -.075), A_(180, -.075)],
    [(0, -.0765), (.013, -.077), (.025, -.078), (.042, -.086), A_(75, -.092), A_(110, -.088), A_(180, -.087)],
    [(0, -.092), (.015, -.093), (.034, -.103), A_(75, -.103), A_(110, -.095), A_(180, -.094)],
    [(0, -.114), (.014, -.114), (.028, -.111), A_(80, -.108), A_(180, -.0975)],
    [("n", 0, -.130, -.029), ("n", .029, -.122, -.044), ("n", .052, -.109, -.078), ("n", .058, -.101, -.117), ("n", 0, -.100, -.164)],
    [("n", 0, -.160, -.052), ("n", .046, -.150, -.080), ("n", .060, -.142, -.125), ("n", 0, -.140, -.172)], [("f", a) for a in (0, 55, 100, 180)]],
  2: [[("e", a, 58) for a in (0, 60, 120, 180)], [(0, .018), (.036, .018), A_(88, .015), A_(180, .015)], [(0, -.006), (.020, -.012), (.044, -.012), A_(92, -.022), A_(180, -.025)],
    [(0, -.045), (.022, -.048), A_(70, -.055), A_(180, -.060)], [(0, -.077), (.027, -.080), A_(92, -.086), A_(180, -.085)], [(0, -.115), (.026, -.112), ("n", .058, -.101, -.117), ("n", 0, -.100, -.164)], [("n", 0, -.200, -.020), ("n", .070, -.185, -.075), ("n", .075, -.172, -.130), ("n", 0, -.190, -.183)]]}
def mask(P, F, UV, eye, rings, up=None):
    t = BVHTree.FromPolygons([Vector(x) for x in P], [tuple(f) for f in F.tolist()]); ax = np.array([0, eye[1], eye[2] - .095]); sees = lambda o, d: t.ray_cast(Vector(o), Vector(-d))
    def at(e, side):
        if e[0] == "e": a, b = np.radians(e[1:3]); d = np.array([np.sin(a) * np.cos(b), np.sin(b), np.cos(a) * np.cos(b)]); o = ax + d
        elif e[0] == "a": a = np.radians(e[1]); d = np.array([np.sin(a), 0, np.cos(a)]); o = ax + [0, e[2], 0] + d
        elif e[0] == "f": a = np.radians(e[1]); d = unit(np.array([np.sin(a), 0, np.cos(a)])); c = P[P[:, 1] < P[:, 1].min() + .035]; q = c[np.argmax(c @ d - 3 * np.abs((c - ax) @ np.cross([0, 1., 0], d)))]; h = t.find_nearest(Vector(q)); return np.array(h[0]), h[2]
        elif e[0] == "n": h = t.find_nearest(Vector(np.array([0, eye[1], eye[2]]) + e[1:])); return np.array(h[0]), h[2]
        else: d = np.array([0, 0, 1.]); o = np.array([e[0], eye[1] + e[1], eye[2] + 1])
        h = sees(o, d); h = h if h[0] is not None else t.find_nearest(Vector(o - d * .9)); return np.array(h[0]), h[2]
    L, V = [], []
    def add(e, side): p, i = at(e, 1); V.append((p * [side, 1, 1], i)); return len(V) - 1
    for r in rings:
        mid = [e for e in r if (e[1] == 0 if isinstance(e[0], str) and e[0] != "n" else (e[1] == 0 if e[0] == "n" else e[0] == 0))]; ends = [e for e in r if isinstance(e[0], str) and (e[1] == 180 or (e[0] == "n" and e[1] == 0 and e[3] < -.1))]; front = [e for e in mid if e not in ends][0]; back = ends[0]; rest_ = [e for e in r if e not in (front, back)]
        b = add(back, 1); right = [add(e, 1) for e in rest_]; f = add(front, 1); left = [add(e, -1) for e in rest_]; L.append(([b] + left[::-1] + [f], [f] + right + [b]))
    X = np.array([v[0] for v in V]); T = []
    for h in L[0]: k = h if h[0] == L[0][0][0] else h[::-1]; T += [(k[0], k[i], k[i + 1], -1) if h is k else (k[0], k[i + 1], k[i], -1) for i in range(1, len(k) - 1)]
    for lay, (a, b) in enumerate(zip(L[:-1], L[1:])):
        for p, q in zip(a, b):
            i = j = 0
            while i < len(p) - 1 or j < len(q) - 1:
                di = np.linalg.norm(X[p[i + 1]] - X[q[j]]) if i < len(p) - 1 else 9; dj = np.linalg.norm(X[p[i]] - X[q[j + 1]]) if j < len(q) - 1 else 9
                if di < dj: T.append((p[i], q[j], p[i + 1], lay)); i += 1
                else: T.append((p[i], q[j], q[j + 1], lay)); j += 1
    out = []
    def bary(p, f): a, b, c = P[F[f]]; M = np.stack([a - c, b - c], 1); w = np.linalg.lstsq(M, p - c, rcond=None)[0]; w = np.clip([w[0], w[1], 1 - w.sum()], 0, 1); return w / w.sum()
    FN = np.cross(P[F[:, 1]] - P[F[:, 0]], P[F[:, 2]] - P[F[:, 0]]); FN = unit(FN)
    g_ = np.arange(len(P))
    while True:
        n_ = g_.copy(); w_ = g_[F].min(1); [np.minimum.at(n_, F[:, k], w_) for k in range(3)]; n_ = n_[n_]
        if (n_ == g_).all(): break
        g_ = n_
    ch = g_[F[:, 0]]; ids, num = np.unique(ch, return_counts=True); big = ids[np.argsort(-num)[:2]]; print("charts", len(ids), sorted(num)[-4:]); ground = {k: (np.where(ch == k)[0], BVHTree.FromPolygons([Vector(x) for x in P], [tuple(f) for f in F[ch == k].tolist()])) for k in big}
    def patch(p, k): i, b_ = ground[k]; h = b_.find_nearest(Vector(p)); f = i[h[2]]; w = bary(np.array(h[0]), f); return (UV[F[f]] * w[:, None]).sum(0), h[3]
    TT = np.array(T); y_ = X[TT[:, :3]]; o_ = y_.mean(1) - np.array([0, 0, ax[2]]); o_[:, 1] = 0; turn = [(np.cross(y_[k, 1] - y_[k, 0], y_[k, 2] - y_[k, 0]) * (o_[k] if k_ else [0, 1., 0])).sum() < 0 for k_ in (0, 1) for k in ((TT[:, 3] >= 0) == k_,)]
    for x in T:
        lay = x[3]; x = x[:3]; x = x[::-1] if turn[int(lay >= 0)] else x
        c = X[list(x)].mean(0); k = min(big, key=lambda q: patch(c, q)[1] + sum(patch(X[i] * .7 + c * .3, q)[1] for i in x) / 3); row = []
        for i in x: n = t.find_nearest(Vector(X[i])); row.append((i, n[2], bary(np.array(n[0]), n[2]), patch(X[i] + (c - X[i]) * (min(.45, .0052 / max(np.linalg.norm(c - X[i]), 1e-6)) if abs(X[i][0]) < .030 and -.086 < X[i][1] - eye[1] < -.070 else min(.4, .006 / max(np.linalg.norm(c - X[i]), 1e-6)) if abs(X[i][0]) < .004 and X[i][2] < eye[2] - .12 else .03), k)[0]))
        out.append(row)
    return len(X), out
def worn(m, cast, puff=0):
    n, rows = cast; C = [c for r in rows for c in r]; i = np.array([c[0] for c in C]); f, w = np.array([c[1] for c in C]), np.array([c[2] for c in C]); mix = lambda A, f, w: (A[m.F[f]] * w[..., None]).sum(1)
    q = m.pick(m.F[f, w.argmax(1)]); q.P = mix(m.P, f, w); q.UV = np.array([c[3] for c in C]); q.F = np.arange(len(C)).reshape(-1, 3); x = q.P[q.F]; fn = np.cross(x[:, 1] - x[:, 0], x[:, 2] - x[:, 0]); s = np.zeros((n, 3)); np.add.at(s, i, np.repeat(fn, 3, 0)); q.N = unit(unit(s[i]) * .65 + unit(mix(m.N, f, w)) * .35)
    c = np.array([0, 0, q.P[:, 2].max() - .115 * puff[1]]); d = q.P - c; low = np.sort(m.P[:, 1])[-1] - .235 * puff[1]; q.P = q.P + q.N * (puff[0] * smooth(.75, 1.15, np.abs(np.arctan2(d[:, 0], d[:, 2]))) * smooth(low - .02, low + .02, q.P[:, 1]))[:, None]
    for k in ("wear", "ao", "thin"): setattr(q, k, mix(getattr(m, k)[:, None], f, w)[:, 0])
    key = np.column_stack([i, np.round(q.UV * 4e3)]).astype(np.int64); _, a, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); o = q.pick(a); o.F = inv.reshape(-1, 3); return o
def inside(m):
    g = np.arange(len(m.P))
    while True:
        n = g.copy(); w = g[m.F].min(1); [np.minimum.at(n, m.F[:, k], w) for k in range(3)]; n = n[n]
        if (n == g).all(): break
        g = n
    ids, num = np.unique(g[m.F[:, 0]], return_counts=True); return ~np.isin(g, ids[np.argsort(-num)[:2]])
_MASK = {}
def masks():
    if not _MASK:
        H_ = [head("men", k) for k in range(HEADS)]; m = H_[0][0]; P = np.mean([h[0].P for h in H_], 0); e = np.mean([h[1].P[h[1].P[:, 0] > 0].mean(0) for h in H_], 0)
        for lv, r in RINGS.items(): _MASK[lv] = mask(P, m.F, m.UV, e, r)
    return _MASK

class Fixed:
    def __init__(s, l): s.l = l
    def level(s, k): return s.l[k]
PARTS, KITS = {}, []
def droop(m, joint, k=1.0):
    x, y = np.abs(m.P[:, 0]) / k, m.P[:, 1]; s = joint[0] / k; a = smooth(s - .110, s - .025, x) * smooth(s + .125, s + .035, x) * smooth(joint[1] - .035 * k, joint[1] + .045 * k, y)
    m.P[:, 1] -= .030 * k * a; m.P[:, 0] -= np.sign(m.P[:, 0]) * .010 * k * a * smooth(s - .02, s + .04, x); return m
def seat(m, J, k, arm, level):
    for sd, a in ((1, 7), (-1, 11)):
        s, e = np.array(J[a], float), np.array(J[a + 1], float); d = unit(e - s); q = m.P - s; t = (q @ d) / k; v = q - (q @ d)[:, None] * d; r = np.linalg.norm(v, axis=1) / k; on = (m.P[:, 0] * sd > 0) & (t < .16)
        g = smooth(-.085, -.045, t) * smooth(.105, .080, r) * smooth(.16, .11, t) * on
        w = np.zeros((len(m.P), 24)); np.add.at(w, (np.arange(len(m.P))[:, None], m.J), m.W); z = np.zeros_like(w); u = smooth(-.045, .045, t); z[:, a] = u; z[:, a - 1] = 1 - u; w = w * (1 - g)[:, None] + z * g[:, None]
        j = np.argsort(-w, 1)[:, :4]; w = np.take_along_axis(w, j, 1); hit = g > 0; m.J[hit] = j[hit]; m.W[hit] = (w / np.maximum(w.sum(1, keepdims=True), 1e-9))[hit]
        out = unit(v + 1e-9); c = smooth(.040, -.005, t) * smooth(.105, .080, r) * on
        if arm:
            on = m.P[:, 0] * sd > 0; top = np.interp(t, [-.06, 0, .05, .085, .11], [.022, .044, .060, .076, .3]) - .002 * level; new = np.minimum(r - (.006 + .003 * level) * smooth(.06, .02, t), top); m.P = np.where(on[:, None], m.P + out * ((new - r) * k)[:, None], m.P); far_ = on & (t < -.05); m.P[far_] += d * ((-.05 - t[far_]) * k)[:, None]; m.P[:, 1] -= .023 * k * on * smooth(.035, -.035, t)
        else: m.P = m.P + out * (.005 * smooth(-.06, -.02, t) * k * c)[:, None]
    return m
def emit(name, items, people, how="warp", allow=None, shade=None):
    L = []
    for k in range(3):
        both = [(i, i.level(k)) for i in items]; both = [(i, m) for i, m in both if m is not None and len(m.F)]; ms = [m for _, m in both]
        if how == "warp" and len(ms) > 1: ms = hide(ms, [not getattr(i, "gear", False) for i, _ in both], [getattr(i, "shell", None) for i, _ in both])
        if not ms: L.append(None); continue
        if how == "head":
            for q in ms:
                if (q.J[:, 0] == 0).all(): q.bind(5)
        m = join(ms); L.append(m)
        if name.split("-")[0] in ("torso", "arms", "cloak", "shoulder") or name == "helm-9": droop(m, SH)
        if name.split("-")[0] in ("torso", "arms"): L[-1] = m = seat(m, rest("men"), 1.0, name.startswith("arms"), k)
        if name.startswith("legs-") and k: ax_ = np.stack([.092 * np.sign(m.P[:, 0]), m.P[:, 1], 0 * m.P[:, 0] - .005], 1); m.P = m.P - unit(m.P - ax_) * ((0, .009, .017)[k] * smooth(.53, .67, m.P[:, 1]))[:, None]
    if shade is not None:
        for k, m in enumerate(L):
            if m is not None:
                occlude(m, shade, rays=20 if k == 0 else 16)
                if name.startswith("torso-"): y, x = m.P[:, 1], np.abs(m.P[:, 0]); under = (np.abs(m.N[:, 1]) < .8) & (m.mat != MAT["leather"]); dark = .50 * np.exp(-(np.minimum(y - 1.022, 0) / .035) ** 2) * (y < 1.03) + .40 * smooth(1.36, 1.43, y) + .30 * smooth(.12, .17, x) * smooth(1.12, 1.2, y); m.ao = np.clip(m.ao * np.where(under, 1 - np.clip(dark, 0, .6), 1), .06, 1)
    for p in people:
        PARTS[f"{p}/{name}"] = [None if m is None else (warped(m, p, allow) if how == "warp" else headed(m, p) if how == "head" else m) for m in L]
        if p == "goblins" and name.split("-")[0] in ("torso", "cloak"):
            for m in PARTS[f"{p}/{name}"]:
                if m is not None: x = np.abs(m.P[:, 0]); m.P[:, 0] += np.sign(m.P[:, 0]) * .040 * smooth(.030, .100, x) * smooth(.74, .95, m.P[:, 1])

def faceuv(m, uv): F = m.F.ravel(); key = np.column_stack([F, np.round(uv.reshape(-1, 2) * 5e4)]).astype(np.int64); _, a, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); q = m.pick(F[a]); q.UV = uv.reshape(-1, 2)[a]; q.F = inv.reshape(-1, 3); return q
def boxed(m): X = np.stack([(m.P[:, 0] - m.P[:, 1]) * R2, (m.P[:, 0] + m.P[:, 1]) * R2, m.P[:, 2]], 1)[m.F]; n = np.abs(np.cross(X[:, 1] - X[:, 0], X[:, 2] - X[:, 0])); return faceuv(m, np.where((n[:, 2] > n[:, 1])[:, None, None], X[..., [0, 1]], X[..., [0, 2]]) + 1.5)
def round_(m, J):
    a, b, c = [np.array(J[i], float) for i in (7, 8, 9)]; X = m.P[m.F]; o1, d1, d2 = a, unit(b - a), unit(c - b); s = (X - a) @ d1; t = np.clip((X - b) @ d2, 0, None); near_ = np.where((s < np.linalg.norm(b - a))[..., None], a + s[..., None] * d1, b + t[..., None] * d2); v = X - near_; g = unit(np.cross(d1, [0, 0, 1.])); an = np.arctan2(v[..., 2], v @ g * (1 if g[1] > 0 else -1)); an = np.where(np.ptp(an, axis=1)[:, None] > np.pi, np.where(an < 0, an + 2 * np.pi, an), an)
    return faceuv(m, np.stack([np.where(s < np.linalg.norm(b - a), s, np.linalg.norm(b - a) + t), an * .045], -1) + 1.5)

def everyone(sec):
    t0 = time.time(); say = lambda *a: print(round(time.time() - t0), *a, flush=True)
    bodymesh = Mesh(MEN, np.concatenate([BF[:, :3], BF[:, [0, 2, 3]]]), N=np.zeros((len(MEN), 3))); bodymesh.F = bodymesh.F[(bodymesh.F[:, 0] != bodymesh.F[:, 2])]
    A = PEOPLES; wool, linen = dict(mat="wool"), dict(mat="linen")
    tA, tB = trunk("tunic-a", "wool", "clothA"), trunk("tunic-b", "linen", "clothC"); sur = trunk("surcoat-a", "wool", "clothA", 42, 34); hau = trunk("hauberk-a", "mail", "metal", 40, 28, thick=.004)
    def under_plate(n, *k, **q):
        Q, w, r = cut(n, 1.375, 1.7, -.003, 1); Q = Q - gridnormal(Q, w) * sgn(Q, w) * .016 * smooth(1.45, 1.39, Q[..., 1:2])
        a, b = piece((Q, w, r), *k, 40, 6, hem=(False, False), **q), piece(cut(n, .3, 1.07, -.003, 1), *k, 46, 22, hem=(False, True), loose=lambda v: smooth(.3, 1, v) * .75, **q)
        a.allow = b.allow = [0, 1, 2, 3, 14, 18]; return [b, a]
    tP, hP = under_plate("tunic-b", "linen", "clothC"), under_plate("hauberk-a", "mail", "metal", thick=.004)
    under = piece(cut("tunic-a", .3, .74, -.004, 1), "wool", "clothA", 32, 8, hem=(False, True), loose=.7); quilted = piece(cut("hauberk-a", .3, 1.7, .006, 2.4), "quilt", "clothB", 40, 28, hem=(False, True), thick=.014)
    sla, tra = limb("sleeve-a", ARMS, 14, 16, "wool", "clothA").level(1), limb("trouser-a", LEGS, 14, 16, "wool", "clothC").level(1)
    shade_t, shade_a, shade_l = bvh([bodymesh, sla, flipx(sla), tra, flipx(tra)]), bvh([bodymesh, tA.level(1)]), bvh([bodymesh, tA.level(1)]); shade = bvh([bodymesh])
    B = lambda **k: Girdle(lambda: belt(**k), k.get("y", 1.045))
    torsos = {"tunic": [yoke("linen", "clothC"), tA, B(gear=("pouch", "knife"))], "jerkin": [yoke("linen", "clothC"), tB, jerkin("leather", "leather"), B(pad=.034, gear=("knife", "pouch", "flask"))], "mail": [under, yoke("quilt", "clothB", .014), hau, B(pad=.030, gear=("pouch", "knife"))], "surcoat": [yoke("quilt", "clothB", .014), sur, B(pad=.034, gear=("pouch",))],
              "quilt": [yoke("linen", "clothC", .012, .78, .020), quilted, B(pad=.036, gear=("knife", "pouch"))], "plate": [*tP, yoke("mail", "metal", .013, .90, .020, .002), breast(), B(y=1.055, pad=.045, gear=("knife", "pouch"))], "furvest": [yoke("linen", "clothC"), tA, jerkin("fur", "hair", .024, .80), B(pad=.044, gear=("pouch", "knife", "flask"))],
              "apron": [yoke("linen", "clothC"), tA, apron(), B(pad=.038, gear=("tools", "pouch", "rope"))], "lord": [under, *hP, yoke("mail", "metal", .013, .90, .020, .002), breast(), B(y=1.055, pad=.045, gear=("horn", "knife"))]}
    if sec.startswith("torso"):
        for n, i in torsos.items(): emit("torso-" + n, stack(i), A, allow=TORSO, shade=shade_t); say(n)
    if sec.startswith("arms"):
        v = shape({**BODY["men"]}); gm, sh = grip(fit(neutral_("men"), "men"), "men", 1)
        hands = {}
        huv = bodyuv(HAND, .36, .80, .205, .20); auv = bodyuv(ARM, 0, .10, .17, .15)
        for p in A:
            q = fit(neutral_(p), p); g, _ = grip(q, p, 1, (26, 44, 26), (24, 26, 20)); g2, _ = grip(q, p, 1, (58, 88, 50), (34, 44, 40)); h, h2 = [bodypiece(g, lambda f: BW[f][:, 9].mean() > .30 or (BW[f][:, 8].mean() > .5 and ((g[f].mean(0) - rest(p)[9]) @ unit(rest(p)[9] - rest(p)[8])) > -.055), huv) for g in (g, g2)]; fa = bodypiece(g, lambda f: BW[f][:, [6, 7, 8, 9]].sum(1).mean() > .38 and (g[f][:, 0].mean() > mix3(rest(p)[7], rest(p)[8], -.80)[0]) and BW[f][:, 9].mean() < .45, auv); hands[p] = (h, fa, h2)
            for h in (h, h2): t = BVHTree.FromPolygons([Vector(x) for x in h.P], [tuple(f) for f in h.F.tolist()]); occlude(h, t, .035, 26, .92)
        SL = lambda n, *a, **k: limb(n, ARMS, *a, **k)
        def suit(*items): r = stack(list(items)); return r + [Flip(q) for q in r]
        woolen = lambda: SL("sleeve-a", 18, 40, "wool", "clothA"); mailed = lambda: SL("mailsleeve-a", 18, 24, "mail", "metal", thick=.004); linens = lambda: SL("sleeve-b", 18, 40, "linen", "clothC")
        arms = {"wool": (suit(woolen()), 0), "woolglove": (suit(woolen()), 1), "bracer": (suit(linens(), Plain(bracer(), cuff(.36, .95, .017, "leather", "leather"))), 0), "mail": (suit(Below(woolen(), 1.265), mailed()), 1), "quilt": (suit(SL("sleeve-b", 16, 30, "quilt", "clothB")), 1), "plate": (suit(Below(woolen(), 1.265), mailed(), Plain(vambrace(), cuff(.16, .93, .022, "steel", "metal"))), 1), "bare": (suit(Plain(bracer(), cuff(.36, .95, .017, "leather", "leather"))), 2)}
        for n, (items, hand) in arms.items():
            emit("arms-" + n, items, A, allow=ARMS + [11, 12, 13, 10], shade=shade_a)
            for p in A:
                h, f, h2 = [x.copy() for x in hands[p]]
                for q in (h, h2, f): q.at[:] = 0
                f.P = f.P - f.N * (.010 * smooth(mix3(rest(p)[7], rest(p)[8], -.12)[0], mix3(rest(p)[7], rest(p)[8], -.40)[0], np.abs(f.P[:, 0])))[:, None]; droop(f, rest(p)[7], rest(p)[7][0] / SH[0])
                for h_ in ((h, h2) if hand == 1 else ()): h_.set(mat="leather", tint="leather"); h_.P += h_.N * .0030; h_.at[:] = 0
                for k, (a, b) in enumerate(((460, 420), (132, 110), (40, 34))):
                    f_ = seat(f.copy(), rest(p), rest(p)[7][0] / SH[0], True, k); add = [boxed(decimate(h, a)), flipx(boxed(decimate(h2, a)))]
                    if hand == 2: z = round_(decimate(f_, b), rest(p)); add += [z, flipx(z)]
                    PARTS[f"{p}/arms-{n}"][k] = join([PARTS[f"{p}/arms-{n}"][k]] + add)
        say("arms")
    if sec.startswith("rest"):
        def suit(*items): r = stack(list(items), .005); return r + [Flip(q) for q in r]
        tr = lambda: limb("trouser-a", LEGS, 15, 20, "wool", "clothC")
        fur = lambda: free(ringed((.092, .42, -.018), (.092, .13, -.012), .072, .062, 24, 14, .010, 1.08, .05), True, 16, 8, "fur", "hair", None, lambda P, A: np.eye(24)[np.full(len(P), 15)], hem=(True, True), thick=.012)
        def shod(top, **k): b = boot(top, **k); b[1].loose_fit = True; return b
        legs = {"wraps": suit(tr(), *shod(.17), wraps()), "tall": suit(tr(), *shod(.40, slouch=.03)), "greaves": suit(tr(), *shod(.20), greave()), "fur": suit(tr(), *shod(.17), fur())}
        for n, i in legs.items(): emit("legs-" + n, i, A, allow=LEGS + [18, 19, 20], shade=shade_l)
        say("legs")
        wide_ = lambda q: (q[0] + np.stack([0 * q[0][..., 0], 0 * q[0][..., 0], -.040 * smooth(1.36, 1.02, q[0][..., 1])], -1) + np.stack([np.sign(q[0][..., 0]) * .022 * smooth(1.36, 1.02, q[0][..., 1]) * smooth(.05, .2, np.abs(q[0][..., 0])), 0 * q[0][..., 0], 0 * q[0][..., 0]], -1), *q[1:]); ck = lambda n, mat, tint, nu, nv: Sheet(*wide_(CLOTH[n]), nu, nv, mat, tint, allow=None, table=drape, hem=(False, True), out=-1 if gridnormal(CLOTH[n][0], False)[..., 2].mean() > 0 else 1, loose=lambda v: smooth(.1, 1, v), thick=.006)
        mantle = lambda: free(np.stack([ringpath(0, 0)[:-1] * 0 + np.stack([np.sin(a := np.arange(28) / 28 * 2 * np.pi) * r * 1.35, y + .008 * np.sin(a * 7 + r * 60), np.cos(a) * r * .95 - .02], 1) for r, y in ((.075, 1.500), (.105, 1.520), (.150, 1.500), (.185, 1.455), (.198, 1.410), (.190, 1.385))]), True, 28, 7, "fur", "hair", [3, 6, 10, 4], thick=.012)
        emit("cloak-long", [ck("cloak-a", "wool", "clothB", 26, 26), cowl()], A, allow=[0, 1, 2, 3, 4, 6, 10, 7, 11, 14, 18, 15, 19], shade=shade); emit("cloak-short", [ck("cape-a", "wool", "clothB", 24, 14), cowl()], A, allow=[0, 1, 2, 3, 4, 6, 10, 7, 11], shade=shade); emit("cloak-cowl", [cowl()], A, allow=[3, 4, 6, 10, 7, 11], shade=shade)
        emit("cloak-fur", [ck("cape-a", "fur", "hair", 24, 14), mantle()], A, allow=[0, 1, 2, 3, 4, 6, 10], shade=shade); emit("cloak-mantle", [mantle()], A, allow=[3, 4, 6, 10], shade=shade)
        emit("shoulder-steel", pair(pauldron()), A, allow=[3, 6, 7, 10, 11], shade=shade); emit("shoulder-iron", pair(pauldron("iron", "metal", 2, 1.12)), A, allow=[3, 6, 7, 10, 11], shade=shade); emit("shoulder-leather", pair(pauldron("leather", "leather", 3, 1.0)), A, allow=[3, 6, 7, 10, 11], shade=shade)
        emit("back-quiver", [Made(quiver)], A, allow=[1, 2, 3], shade=shade)
        dr = [Solid(join([lathe([(.155, -.15), (.165, -.145), (.165, .145), (.155, .15)], 20, "wood", "device", frame((.25, 1, .12)), (.10, .86, .27)), lathe([(.002, .152), (.157, .152), (.168, .146), (.170, .115), (.166, .112)], 20, "leather", "none", frame((.25, 1, .12)), (.10, .86, .27)), lathe([(.166, -.112), (.170, -.115), (.168, -.146), (.157, -.152), (.002, -.152)], 20, "leather", "none", frame((.25, 1, .12)), (.10, .86, .27)), *[tube([np.array([.10, .86, .27]) + frame((.25, 1, .12)) @ np.array([np.cos(a) * .171, np.sin(a) * .171, .12 * (-1) ** i]) for i, a in enumerate(np.linspace(0, 2 * np.pi, 21))], .003, 4, "string", cap=False)]]).bind(0), .4, .15), Solid(strap([(.12, 1.02, .16), (.02, 1.25, .16), (-.09, 1.44, .06), (-.08, 1.40, -.10), (.02, 1.2, -.14), (.14, 1.03, -.06), (.12, 1.02, .16)], .045), .4, .2)]; emit("back-drum", dr, A, allow=[0, 1, 2, 3])
        say("body gear")
        for i in range(18): emit(f"helm-{i}", [hooded(pad=.013)] if i == 9 else H(i), A, "head", shade=bvh([bodymesh])); 
        say("helms")
    if sec.startswith("heads"):
        for p in sec.split(":")[1].split(","):
            v = person(p, 0)[0]; cast_ = [head(p, k) for k in range(HEADS)]; trees = [BVHTree.FromPolygons([Vector(x) for x in q[0].P], [tuple(f) for f in q[0].F.tolist()]) for q in cast_]; size_ = BUILDS[p][6]
            def clear(P, off, most=None):
                off *= size_ if most else 1
                for _ in range(2):
                    for t in trees:
                        for i, x in enumerate(P):
                            if x[1] < rest(p)[5][1] - .05: continue
                            h = t.find_nearest(Vector(x), .05)
                            if h[0] is None: continue
                            d = (x - np.array(h[0])) @ np.array(h[1])
                            if d < off: P[i] = x + np.array(h[1]) * (off - d)
                            elif most and x[1] > rest(p)[5][1] + .01 and d > most * size_: P[i] = x - np.array(h[1]) * (d - most * size_)
                return P
            def waves(m, much, tips):
                c = rest(p)[5]; a = np.arctan2(m.P[:, 0], m.P[:, 2] - c[2] + .03); t = smooth(.06, -.16, (m.P[:, 1] - c[1]) / size_); y = m.P[:, 1] / size_; lock = np.abs(np.sin(a * 9 + 1.2 * np.sin(y * 21 + a * 2))) ** .7 - .55 + .35 * np.sin(a * 23 + y * 30); o = unit(np.stack([np.sin(a), 0 * a, np.cos(a)], 1)); m.P = m.P + o * (lock * much * (.35 + .65 * t))[:, None]; m.P[:, 1] -= tips * t ** 2 * (.5 + .5 * np.sin(a * 13 + 2 * np.sin(a * 5))); return m
            for n, path, rect, a, b, c in (("short", "makehuman_system_assets/hair/short02/short02.obj", "short02", 700, 220, 40), ("crop", "makehuman_system_assets/hair/short04/short04.obj", "short04", 700, 220, 40), ("long", "makehuman_system_assets/hair/long01/long01.obj", "long01", 900, 260, 50), ("tail", "makehuman_system_assets/hair/ponytail01/ponytail01.obj", "pony", 900, 260, 50)):
                if not os.path.exists(PACK + "/" + path): continue
                m = carded(path, v, p, HAIR[rect]); t = smooth(1.56, 1.40, (m.P[:, 1] - rest(p)[5][1]) / BUILDS[p][6] + 1.585); m.J[:, 1] = 3; m.W[:, 0] = 1 - t; m.W[:, 1] = t; m.loose[:] = t * .5; e_ = np.array(rest(p)[5]); sq = .94 if n == "long" else 1; m.P[:, 0] = e_[0] + (m.P[:, 0] - e_[0]) * sq; m = waves(m, .0055, .045) if n in ("long", "tail") else m; m.P = clear(m.P, .0055 * size_); PARTS[f"{p}/hair-{n}"] = [strands(m, (a * 2, 230, 74), clear)[0]] + lowhair(m, rest(p)[5], size_, n)
                if n in ("long",):
                    e = (m.P[:, 1] - rest(p)[5][1]) / BUILDS[p][6]; o = m.copy(); o.F = o.F[(e[o.F] < .035).all(1)]; r = np.hypot(o.P[:, 0], o.P[:, 2]); o.P[:, [0, 2]] *= .97; PARTS[f"{p}/hair-under"] = strands(o, (900, 90, 24), clear)
            for k in range(HEADS):
                m, eye, extra, b, age = cast_[k]; tt = BVHTree.FromPolygons([Vector(x) for x in m.P], [tuple(f) for f in m.F.tolist()]); occlude(m, tt, .10, 18, .75); eye.ao[:] = np.clip(.62 - .42 * smooth(-.002, .006, (eye.P[:, 1] - eye.P[:, 1].mean()) / BUILDS[p][6]), .15, 1); ec = [eye.P[(eye.P[:, 0] > 0) == b_].mean(0) for b_ in (True, False)]; ed = np.minimum(*[np.linalg.norm((m.P - c_) / BUILDS[p][6], axis=1) for c_ in ec]); m.ao = np.maximum(m.ao, .74 * smooth(.036, .020, ed)); m.ao[inside(m) & (np.abs(m.P[:, 0]) < .034 * BUILDS[p][6]) & (m.P[:, 1] < eye.P[:, 1].mean() - .06 * BUILDS[p][6])] = .02
                near_ = (m.P[:, 1] > rest(p)[5][1] - .06); ear = np.abs(m.P[:, 0]) > np.percentile(np.abs(m.P[near_, 0]), 96) - .006; m.thin[:] = np.clip(ear * near_ * .85, 0, 1); tip = m.P[:, 2] > m.P[:, 2].max() - .016 * BUILDS[p][6]; m.thin[tip] = .5; u_ = BUILDS[p][6]; ey = eye.P.mean(0); yy, zz = (m.P[:, 1] - ey[1]) / u_, (m.P[:, 2] - ey[2]) / u_; line = np.interp(-zz, [0, .045, .085, .105, .125, .16], [.062, .060, .030, .012, -.050, -.070]); m.wear[:] = np.where(ear & (yy < .03) & (zz > -.13), 0, smooth(-.010, .012, yy - line))
                fl = lambda n, d: eyeflat(eye, BUILDS[p][6], n, d); PARTS[f"{p}/head-{k}"] = [join([q, e_] + [decimate(x, d) for x in extra]) for q, e_, d in ((decimate(m, 3000), eye, 40), (worn(m, masks()[1], (.0035, BUILDS[p][6])), fl(8, .0030), 12), (worn(m, masks()[2], (.0080, BUILDS[p][6])), fl(6, .0050), 4))]
                if b is not None:
                    for i, x in enumerate(b.P):
                        h = tt.find_nearest(Vector(x), .06)
                        if h[0] is None: continue
                        q_, n_ = np.array(h[0]), np.array(h[1]); d_ = (x - q_) @ n_
                        if d_ < .0045 * u_: b.P[i] = x + n_ * (.0045 * u_ - d_)
                    PARTS[f"{p}/beard-{k}"] = [strands(b, (1500, 460, 70))[0]] + lowbeard(b, MOUTH[(p, k)], BUILDS[p][6], tt)
            say(p, "heads")
    if sec.startswith("racks"):
        scale = {"orcs": 1.08, "goblins": .84, "clans": 1.02, "men": 1, "elves": 1.03, "dwarves": .94}
        W = dict(sword=sword(), broad=sword(.70, .062, .15, .2, True, "ball"), cleaver=cleaver(), spear=spear(), pike=spear(2.7, .30, .05, .36), axe=axe(), beardaxe=axe(.80, .20, reach=.115, high=.055, drop=.125, beard=.03), greataxe=greataxe(), hammer=hammer(), mallet=mallet(), pick=pick(), mace=mace(), glaive=glaive(), knife=longknife(), stick=join([pole(-.05, .30, .008, .0065, 6, seg=4), ball((0, 0, .31), .014, "wood", n=8)]))
        for n, m in W.items():
            for p in A: PARTS[f"{p}/weapon-{n}"] = [None if q is None else handled(q, p, False, scale[p]) for q in (Solid(m, .45, .16).level(k) for k in range(3))]
        O = dict(round=(shielded(round_shield()), .02), kite=(shielded(kite()), .02), heater=(shielded(heater()), .02), slab=(shielded(slabshield()), .02), buckler=(shielded(buckler()), .02), clad=(shielded(round_shield(.36, .06, "iron")), .02), longbow=(bow(.90, .15), 0), shortbow=(bow(.58, .15, .30, .0125), 0), warbow=(bow(.80, .17, .22, .013), 0), stick=(W["stick"], 0), knife=(W["knife"], 0))
        for n, (m, push) in O.items():
            for p in A: q = [handled(Solid(m, .45, .18).level(k), p, True, scale[p] if n != "round" or p != "goblins" else .7) for k in range(3)]; [x.move(None, np.array([R2, R2, 0]) * push) for x in q]; PARTS[f"{p}/off-{n}"] = q
        def banner(fork):
            NU, NV = 40, 30; u = np.linspace(0, 1, NU); v = np.linspace(0, 1, NV)[:, None]; L = 1.25 * (1 - (.22 if fork else .10) * (np.abs(v - .5) * -2 + 1)); X = L * u; Q = np.stack([.05 * np.sin(u * 8 + v * 2) * u + .03 * np.sin(u * 15 - v * 3) * u, -X - .015, 2.02 - .80 * v - .14 * u ** 2 * (1 + .3 * v) + 0 * u], -1)
            s = Sheet(Q, False, DEVICE, 18, 9, "cloth", "device", hem=(False, False), allow=None, thick=.002, thin=.6, loose=lambda t: 0 * t); m = s.level(0); m.N = unit(m.N); r = m.copy(); r.F = r.F[:, ::-1]; r.N = -r.N; return join([m, r, tube([(0, -.0, 2.04), (0, -.5, 2.05), (0, -1.0, 2.0)], .009, 6, "wood"), pole(-1.0, 2.20, .018, .015, 8, seg=11), leaf(.22, .05, .012, .6, True, 6).move(None, (0, 0, 2.2)), ball((0, 0, 2.18), .022, "brass", tint="metal")]).move(EDGE)
        for p in A:
            m = banner(PEOPLES.index(p) < 3)
            PARTS[f"{p}/weapon-banner"] = [handled(Solid(m, .4, .14).level(k), p, False, 1) for k in range(3)]
        say("arms racks", len(PARTS))
    return PARTS

def neutral_(p):
    import body
    return body.neutral(p)

if __name__ == "__main__":
    sec = args[0]; everyone(sec); pickle.dump(PARTS, open(HOME + "/work/parts-" + sec.replace(":", "-").replace(",", "-") + ".pkl", "wb"))
