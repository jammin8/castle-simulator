import bpy, sys, os
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
HOME = os.path.expanduser("~/.t3/scratch/vesper-figures")
name = sys.argv[sys.argv.index("--") + 1]
D = np.load(HOME + "/work/body.npz")
V, F, W = D["men"], D["faces"], D["weights"]
arms = W[:, [7, 8, 9]].sum(1) + W[:, [11, 12, 13]].sum(1)
armL = W[:, [7, 8, 9]].sum(1)
legL = W[:, [14, 15, 16, 17]].sum(1)
head = W[:, 5]
rng = np.random.default_rng(sum(map(ord, name)))
fa = lambda w: w[F].mean(1)
tree = lambda mask: BVHTree.FromPolygons([Vector(x) for x in V], [tuple(dict.fromkeys(f)) for f in F[mask].tolist()])

def smooth(a, n, axis, wrap):
    for _ in range(n):
        if wrap: a = (np.roll(a, 1, axis) + 2 * a + np.roll(a, -1, axis)) / 4
        else:
            p = np.concatenate([np.take(a, [0], axis), a, np.take(a, [-1], axis)], axis)
            i = np.arange(1, a.shape[axis] + 1)
            a = (np.take(p, i - 1, axis) + 2 * np.take(p, i, axis) + np.take(p, i + 1, axis)) / 4
    return a

def cast(t, o, d, far=.6, last=True):
    best, p, gone = None, Vector(o), 0.0
    for _ in range(12):
        hit = t.ray_cast(p, Vector(d), far - gone)
        if hit[0] is None: break
        gone += hit[3] + 1e-4; best = gone; p = Vector(o) + Vector(d) * gone
        if not last: break
    return best

def fill(R):
    for j in range(R.shape[0]):
        r = R[j]; bad = np.isnan(r)
        if bad.all(): R[j] = R[j - 1] if j else .15; continue
        if bad.any():
            i = np.arange(len(r)); g = i[~bad]
            R[j] = np.interp(i, np.concatenate([g - len(r), g, g + len(r)]), np.tile(r[~bad], 3))
    return R

def calm(R):
    for _ in range(3):
        m = np.median(np.stack([np.roll(R, k, 1) for k in range(-4, 5)]), 0)
        R = np.where(np.abs(R - m) > .02, m, R)
    return R

def torso(nu, nv, top, hem, ease, flare=0.0, neck=58):
    t = tree((fa(arms) < .35) & (fa(W[:, 4] + W[:, 5]) < .75))
    mid = 1.30
    path = []
    down = mid - hem; arc = .20 * np.radians(neck)
    total = down + arc
    P = np.zeros((nv, nu, 3)); O = np.zeros_like(P); Dn = np.zeros_like(P); R = np.full((nv, nu), np.nan)
    for j in range(nv):
        s = j / (nv - 1) * total
        for i in range(nu):
            a = i / nu * 2 * np.pi
            if s < arc:
                e = np.radians(neck) * (1 - s / arc); o = (0, mid, -.02); d = (np.sin(a) * np.cos(e), np.sin(e), np.cos(a) * np.cos(e))
            else:
                o = (0, mid - (s - arc), -.02 + .02 * min(1, (s - arc) / .3)); d = (np.sin(a), 0, np.cos(a))
            O[j, i], Dn[j, i] = o, d
            h = cast(t, o, d)
            if h: R[j, i] = h
    R = calm(fill(R))
    y = O[:, 0, 1]
    for j in range(nv):
        if y[j] < .95:
            q = np.stack([np.sin(np.arange(nu) / nu * 2 * np.pi), np.cos(np.arange(nu) / nu * 2 * np.pi)], 1)
            pts = q * R[j][:, None]
            sup = (pts @ q.T).max(0)
            k = min(1, (.95 - y[j]) / .12)
            hull = np.array([min(sup[(i + m) % nu] / max(.2, np.cos(m / nu * 2 * np.pi)) for m in range(-nu // 6, nu // 6)) for i in range(nu)])
            R[j] = R[j] * (1 - k) + hull * k
    R = smooth(smooth(R, 4, 1, True), 3, 0, False)
    R = R + ease + flare * np.clip((.98 - y) / .35, 0, 1)[:, None]
    return O + Dn * R[..., None], y

def tube(mask, a, b, nu, nv, ease, side):
    t = tree(mask)
    a, b = np.array(a), np.array(b); ax = (b - a) / np.linalg.norm(b - a)
    f = np.array([0, 0, 1.0]); f -= ax * (f @ ax); f /= np.linalg.norm(f); g = np.cross(ax, f)
    P = np.zeros((nv, nu, 3)); R = np.full((nv, nu), np.nan); C = []
    for j in range(nv):
        o = a + (b - a) * j / (nv - 1); C.append(o)
        for i in range(nu):
            q = i / nu * 2 * np.pi; h = cast(t, o, f * np.cos(q) + g * np.sin(q), .25)
            if h: R[j, i] = h
    R = smooth(smooth(calm(fill(R)), 3, 1, True), 3, 0, False) + ease
    q = np.arange(nu) / nu * 2 * np.pi
    return np.array(C)[:, None] + R[..., None] * (f * np.cos(q)[:, None] + g * np.sin(q)[:, None])[None]

def simulate(P, wrap, pin, grow, frames=30, mass=.35, stiff=20, bend=.6, gravity=1.0, body=None, thick=.004, selfhit=False, seed=0, noise=.004, damp=5):
    nv, nu, _ = P.shape
    bpy.ops.wm.read_factory_settings(use_empty=True)
    S = bpy.context.scene
    z = lambda p: np.stack([p[..., 0], -p[..., 2], p[..., 1]], -1)
    fc = []
    for j in range(nv - 1):
        for i in range(nu if wrap else nu - 1):
            k = (i + 1) % nu; fc.append((j * nu + i, j * nu + k, (j + 1) * nu + k, (j + 1) * nu + i))
    n = rng.normal(0, 1, P.shape)
    n = smooth(smooth(n, 6, 1, wrap), 6, 0, False); n *= noise / max(n.std(), 1e-6)
    P0 = P + n * (1 - pin.reshape(nv, -1, 1))
    m = bpy.data.meshes.new("c"); m.from_pydata(z(P0).reshape(-1, 3).tolist(), [], fc)
    o = bpy.data.objects.new("c", m); S.collection.objects.link(o)
    g = o.vertex_groups.new(name="pin")
    full = np.broadcast_to(pin, (nv, nu)).ravel()
    for i, w in enumerate(full):
        if w > 0: g.add([i], float(w), "REPLACE")
    if body is not None:
        bm = bpy.data.meshes.new("b"); used = np.unique(F[body]); new = np.full(len(V), 0); new[used] = np.arange(len(used)); bm.from_pydata(z(V[used]).tolist(), [], [tuple(dict.fromkeys(f)) for f in new[F[body]].tolist()])
        bo = bpy.data.objects.new("b", bm); S.collection.objects.link(bo)
        bo.modifiers.new("c", "COLLISION"); bo.collision.thickness_outer = thick; bo.collision.cloth_friction = 12; bo.collision.damping = .5
    c = o.modifiers.new("cloth", "CLOTH"); s = c.settings
    s.quality = 5; s.mass = mass; s.tension_stiffness = stiff; s.compression_stiffness = stiff; s.shear_stiffness = stiff * .5; s.bending_stiffness = bend
    s.tension_damping = damp; s.compression_damping = damp; s.shear_damping = damp; s.air_damping = 3
    s.vertex_group_mass = "pin"; s.pin_stiffness = 1; s.shrink_min = -grow; s.shrink_max = -grow
    s.effector_weights.gravity = gravity
    k = c.collision_settings; k.collision_quality = 2; k.distance_min = thick; k.use_self_collision = selfhit; k.self_distance_min = .004
    c.point_cache.frame_end = frames; S.frame_end = frames
    import time; t0 = time.time()
    for f in range(1, frames + 1):
        S.frame_set(f)
        if f % 5 == 0: print(f, round(time.time() - t0), flush=True)
    e = o.evaluated_get(bpy.context.evaluated_depsgraph_get()).to_mesh()
    q = np.empty(len(e.vertices) * 3); e.vertices.foreach_get("co", q); q = q.reshape(nv, nu, 3)
    return np.stack([q[..., 0], q[..., 2], -q[..., 1]], -1)

def rows(nv, y, *spans):
    p = np.zeros((nv, 1))
    for lo, hi, w in spans: p[(y >= lo) & (y <= hi)] = w
    return p

J = lambda a, b, t: tuple(np.array(a) + (np.array(b) - np.array(a)) * t)
sh, el, wr = (.185, 1.435, -.03), (.390, 1.230, -.03), (.570, 1.050, -.03)
noarm = fa(arms) < .5
kind = name.split("-")[0]
if kind in ("tunic", "surcoat", "hauberk", "robe"):
    o = dict(tunic=(.012, .60, .13, .5, .3, .10), surcoat=(.024, .56, .10, .9, .35, .12), hauberk=(.020, .66, .045, 3, .9, .035), robe=(.016, .42, .12, 1.2, .4, .16))[kind]
    nu, nv = 104, 96
    P, y = torso(nu, nv, 1.45, o[1], o[0], o[5])
    a = np.arange(nu) / nu * 2 * np.pi
    waist = np.exp(-((y - 1.045) / .022) ** 2)[:, None]
    ctr = np.array([0, 0, 0.0]); d = P - np.stack([np.zeros((nv, nu)), P[..., 1], np.zeros((nv, nu))], -1)
    ruffle = 1 + waist * (-.045 + .02 * np.sin(a * 17 + rng.random() * 6 + 2 * np.sin(a * 3)))
    P = P * np.array([0, 1, 0]) + d * ruffle[..., None]
    pin = rows(nv, y, (1.035, 1.055, 1)); pin[:3] = 1
    Q = simulate(P, True, pin, o[2], mass=o[3], bend=o[4], body=noarm, frames=32, stiff=20 if kind != "hauberk" else 40)
elif kind in ("sleeve", "mailsleeve", "quiltsleeve"):
    o = dict(sleeve=(.012, .16, .93, .4, .4), mailsleeve=(.026, .05, .60, 2, .8), quiltsleeve=(.02, .05, .95, 1, 6))[kind]
    P = tube(fa(armL) > .3, J(sh, el, -.02), J(sh, wr, o[2]), 52, 78, o[0], 1)
    pin = np.zeros((78, 1)); pin[:4] = 1
    if kind != "mailsleeve": pin[-4:] = 1
    Q = simulate(P, True, pin, o[1], mass=o[3], bend=o[4], body=fa(armL) > .15, frames=30)
elif kind in ("trouser", "hose"):
    o = dict(trouser=(.014, .13, .5, .5), hose=(.005, .04, .4, .4))[kind]
    P = tube(fa(legL) > .5, (.092, .93, -.005), (.092, .14, -.01), 56, 92, o[0], 1)
    pin = np.zeros((92, 1)); pin[:4] = 1; pin[-6:] = 1
    Q = simulate(P, True, pin, o[1], mass=o[2], bend=o[3], body=fa(legL) > .3, frames=30)
elif kind in ("cloak", "cape"):
    nu, nv = 88, 100
    length = 1.12 if kind == "cloak" else .62
    u = np.linspace(-1, 1, nu); P = np.zeros((nv, nu, 3))
    t = tree(fa(arms) < .75)
    for j in range(nv):
        v = j / (nv - 1); s = v * length
        for i in range(nu):
            a = u[i] * np.radians(118 - 26 * min(1, v * 2))
            fold = .012 * np.sin(u[i] * 23) * min(1, v * 4)
            over = min(1, s / .13)
            r = .095 + .115 * over + .10 * v + fold
            x, zc = np.sin(a) * r * 1.22, -np.cos(a) * r * (.9 + .1 * v) - .012 - .03 * v
            P[j, i] = (x, 1.485 - .055 * over ** 2 - max(0, s - .13), zc)
    pin = np.zeros((nv, 1)); pin[:4] = 1
    Q = simulate(P, False, pin, .06, mass=.8, bend=.8, body=fa(arms) < .75, frames=45, thick=.012)
np.savez(HOME + f"/work/sim-{name}.npz", P=P, Q=Q)
print("done", name, np.abs(Q - P).max(), Q.reshape(-1, 3).min(0), Q.reshape(-1, 3).max(0))
