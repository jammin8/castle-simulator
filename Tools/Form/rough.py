import json, math, os, re, sys
import numpy as np
from scipy import ndimage
HOME = os.path.expanduser("~/.t3/scratch"); NEAR, LEVEL = .95, .4; STEP, X0, Z0, H, W = 0.5, -256.0, -312.0, 1153, 1025
LIFT = dict(boulders=1.3, broken=.6, coarse_scree=.7, fine_scree=-.2, slab=-1.0, gravel=-.4, soil=-.2, mud=-1.0, bog=-.6, snow=-1.3)
def fold(q, k): h, w = q.shape[0]//k*k, q.shape[1]//k*k; return q[:h, :w].reshape(h//k, k, w//k, k).mean((1, 3))
def spread(q, k): z, x = np.mgrid[:H, :W]; return ndimage.map_coordinates(q, [(z+.5)/k-.5, (x+.5)/k-.5], order=1, mode="nearest")
TENT = np.array([1, 2, 3, 4, 5, 4, 3, 2, 1])/25.0
def calm(q): return ndimage.correlate1d(ndimage.correlate1d(q, TENT, 0, mode="nearest"), TENT, 1, mode="nearest")
def strength(h): return [np.sqrt(calm(fold((ndimage.gaussian_filter(h, s, truncate=3)-ndimage.gaussian_filter(h, 2*s, truncate=3))**2, 8))) for s in (0.5, 1.0)]
def steepness(h, s): z, x = np.gradient(ndimage.gaussian_filter(h, s, truncate=3), STEP); return np.degrees(np.arctan(np.hypot(x, z))), np.arctan2(z, x)
def away(points, closed=True):
    p = np.asarray(points, float); m = np.ones((H, W), bool); q = np.vstack([p, p[:1]]) if closed else p
    for a, b in zip(q, q[1:]):
        n = int(np.hypot(*(b-a))/.2)+2; t = np.linspace(0, 1, n)[:, None]; s = a+(b-a)*t; i, j = np.round((s[:, 1]-Z0)/STEP).astype(int), np.round((s[:, 0]-X0)/STEP).astype(int); k = (i >= 0) & (i < H) & (j >= 0) & (j < W); m[i[k], j[k]] = False
    return ndimage.distance_transform_edt(m)*STEP
def ease(v, a, b): t = np.clip((v-a)/(b-a), 0, 1); return t*t*(3-2*t)
def field(r, size): g = ndimage.gaussian_filter(r.standard_normal((H//4+2, W//4+2)), size/2, mode="wrap"); return spread(g/g.std(), 4)
BANDS = (1, 2, 4, 8)
def measure(h, b): s = b/STEP/4; g = lambda q, v: ndimage.gaussian_filter(q, v, truncate=3); return np.sqrt(calm(fold((g(h, s)-g(h, 2*s))**2, 8)))
def splat(r, size, count, shape, turn, long, power, up, chance):
    y, x = r.uniform(0, H, count), r.uniform(0, W, count); i, j = y.astype(int), x.astype(int); keep = r.random(count) < chance[i, j]; y, x, i, j = y[keep], x[keep], i[keep], j[keep]; n = len(y); R = size/STEP*np.exp(r.normal(0, .3, n)); e = np.exp(r.uniform(0, math.log(long), n)); a = turn[i, j]+r.normal(0, .35, n); tall = np.minimum(r.pareto(power, n)+1, 5)*np.where(r.random(n) < up, 1, -1); co, si = np.cos(a), np.sin(a); m = int(math.ceil(size/STEP*2.2))+1; v, u = np.mgrid[-m:m+1, -m:m+1]; out = np.zeros((H, W))
    for t in range(0, n, 40000):
        q = slice(t, t+40000); dy, dx = v[None]+i[q, None, None]-y[q, None, None]+.5, u[None]+j[q, None, None]-x[q, None, None]+.5; p, s = (dx*co[q, None, None]+dy*si[q, None, None])/(R[q, None, None]*e[q, None, None]), (dy*co[q, None, None]-dx*si[q, None, None])/R[q, None, None]*np.sqrt(e[q, None, None]); d = p*p+s*s
        z = np.exp(-1.4*d) if shape == "mound" else np.sqrt(np.clip(1-d*.8, 0, 1)) if shape == "stone" else np.clip(1-np.maximum(np.abs(p), np.abs(s))*.9, 0, .45)/.45
        ii, jj = np.clip(i[q, None, None]+v, 0, H-1), np.clip(j[q, None, None]+u, 0, W-1); out += np.bincount((ii*W+jj).ravel(), (z*tall[q, None, None]).ravel(), H*W).reshape(H, W)
    return out
def drawn(q, turn, length, steps=9):
    z, x = np.mgrid[:H, :W].astype(float); out = q.copy()
    for way in (1, -1):
        a, b = z.copy(), x.copy()
        for _ in range(steps//2): t = turn[np.clip(a, 0, H-1).astype(int), np.clip(b, 0, W-1).astype(int)]; a += way*np.sin(t)*length/steps/STEP; b += way*np.cos(t)*length/steps/STEP; out += ndimage.map_coordinates(q, [a, b], order=1, mode="reflect")
    return out
def invent(b, r, wide, aspect, stony, turfy):
    area = H*W*STEP*STEP; s1 = b/STEP/4; g = lambda q, v: ndimage.gaussian_filter(q, v, mode="reflect"); unit = lambda q: (lambda d: d/d.std())(g(q, s1*.8)-g(q, 2.2*s1)); free = math.pi*field(r, 5*b+4); steep = ease(wide, 8, 22); a = field(r, 9.0) > -.2; turn = np.where(a, aspect*steep+free*(1-steep), free); one = np.ones((H, W))
    mounds = unit(splat(r, .34*b, int(area*.55/b/b), "mound", turn, 2.2, 3.2, .56, one)); stones = unit(splat(r, .3*b, int(area*.35/b/b), "stone", turn, 1.8, 2.4, .93, .12+.88*stony)); slabs = unit(splat(r, .32*b, int(area*.2/b/b), "slab", turn, 2.6, 2.8, .7, .15+.85*stony)); grain = unit(r.standard_normal((H, W)) if b < 2 else spread(r.standard_normal((H//2+2, W//2+2)), 2)); rills = unit(drawn(g(r.standard_normal((H, W)), s1), turn, 2.4*b))
    t = np.sqrt(.42-.22*stony)*mounds+np.sqrt(.12+.36*stony)*stones+np.sqrt(.02+.16*stony)*slabs+np.sqrt(.26 if b < 2 else .2)*grain+np.sqrt((.05 if b < 4 else .16)+(.05 if b < 4 else .22)*steep*(1-stony))*rills; t *= np.exp(.85*field(r, 1.5*b+1)+.30*field(r, 6*b+3)); return t
def pools(h):
    import heapq
    z = h[:H//2*2, :W//2*2].reshape(H//2, 2, W//2, 2).mean((1, 3)); n, m = z.shape; q = z.ravel().tolist(); o = [1e9]*len(q); done = bytearray(len(q)); heap = []
    for i in range(n):
        for j in (range(m) if i in (0, n-1) else (0, m-1)): k = i*m+j; o[k] = q[k]; heap.append((q[k], k)); done[k] = 1
    heapq.heapify(heap); pop, push = heapq.heappop, heapq.heappush; near = (-m-1, -m, -m+1, -1, 1, m-1, m, m+1)
    while heap:
        v, k = pop(heap)
        for d in near:
            t = k+d
            if 0 <= t < n*m and not done[t]: done[t] = 1; w = q[t]; w = w if w > v else v; o[t] = w; push(heap, (w, t))
    return np.array(o).reshape(n, m)-z
def rough(h, kinds, names, ring, plan, doors=(), seed=2026):
    from scipy.special import ndtr
    r = np.random.default_rng(seed); q = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "rough.json"))); wide, aspect = steepness(h, 8); near, _ = steepness(h, 3); is_ = lambda n: kinds == names.index(n) if n in names else np.zeros((H, W), bool)
    hump = ndimage.gaussian_filter(h, 4)-ndimage.gaussian_filter(h, 16); hump = np.clip(hump/np.maximum(ndimage.gaussian_filter(np.abs(hump), 40), .02), -2, 2)
    ways = np.minimum.reduce([away([p[:2] for p in w["points"]], False)-w["width"]/2 for w in plan["roads"]]); wall = away(ring); close = 1-ease(np.minimum(ways+8, wall), 25, 45)
    lift = np.zeros((H, W))
    for n, v in LIFT.items(): lift += v*is_(n)
    lift = ndimage.gaussian_filter(lift, 2.5); u = (.66*field(r, 10.0)+.24*field(r, 4.0)+.26*hump)*(1-.4*close)+NEAR*close; stony = np.clip(.16+.32*ease(wide, 24, 40)+.12*close+.45*np.clip(lift, -1, 1.2)+.22*field(r, 14.0), 0, 1); sl, qs = q["slope"], q["share"]; easy = np.maximum(ndimage.gaussian_filter(wide, 18)*.7+wide*.3+3.0*field(r, 13.0), 1.5); ks = np.interp(np.minimum(easy, 48), sl, np.arange(len(sl))); add = np.zeros((H, W)); want = np.zeros((H, W))
    gentle = 1-ease(wide, 11, 24); wild = ease(field(r, 16.0), .9, 1.7); beside = 1-ease(ways, 4, 12); hold = np.maximum(gentle*(1-.55*wild), beside); hold = np.maximum(hold, .45*(1-gentle)); LESS = {1: .62, 2: .84, 4: .9, 8: .93}
    for b in BANDS:
        share = ndtr((u+.35*field(r, 5.0+b))/1.06+lift); kq = np.interp(np.clip(share, .03, .97), qs, np.arange(len(qs))); w = np.exp(ndimage.map_coordinates(np.log(np.array(q["bands"][str(b)])), [ks, kq], order=1, mode="nearest"))*(1+LEVEL*close*(1-ease(wide, 10, 24))); mine = spread(measure(h+add, b), 8); t = invent(b, r, wide, aspect, stony, 1-stony); got = spread(measure(t, b), 8); need = np.sqrt(np.maximum(w*w-mine*mine, (.12*w)**2)); add += t*need/np.maximum(got, .3)*(1-LESS[b]*hold); want += w*w*(b < 8)
    want = np.sqrt(want)
    add -= ndimage.gaussian_filter(add, 14); cap = np.minimum(.12+3.4*want, .85); add = cap*np.tanh(add/cap); keep = 1-ease(near, 46, 54)
    soft = lambda m, v: 1-(1-v)*np.clip(ndimage.gaussian_filter(m.astype(float), 1.5)*1.6, 0, 1); keep *= soft(is_("cut"), .25)*soft(is_("bed_shallow")|is_("bed_deep"), .6); keep *= ease(wall, .5, 3.2)
    for dx, dz, dw in doors:
        i0, i1, j0, j1 = [int(v) for v in ((dz-Z0-dw-5)/STEP, (dz-Z0+dw+5)/STEP, (dx-X0-dw-5)/STEP, (dx-X0+dw+5)/STEP)]; i0, j0 = max(i0, 0), max(j0, 0)
        if i1 > i0 and j1 > j0: z, x = np.mgrid[i0:min(i1, H), j0:min(j1, W)]*STEP; keep[i0:i1, j0:j1] *= ease(np.hypot(x+X0-dx, z+Z0-dz), dw/2+.8, dw/2+3)
    for b in plan["buildings"].values():
        a = b["turn"]; z, x = np.mgrid[:H, :W]*STEP; x = x+X0-b["at"][0]; z = z+Z0-b["at"][1]; e = np.maximum(np.abs(x*math.cos(a)-z*math.sin(a))-b["size"][0]/2, np.abs(z*math.cos(a)+x*math.sin(a))-b["size"][1]/2); keep *= .15+.85*ease(e, .3, 3)
    road = np.maximum(1-ease(ways, 0, 1.2), 1-ease(ndimage.distance_transform_edt(~is_("road"))*STEP if is_("road").any() else np.full((H, W), 9.0), 0, 1.5)); add = add*keep; add = add*(1-road)+.07*np.tanh(add*.2/.07)*road
    for _ in range(2):
        up = spread(np.clip(pools(h+add)-pools(h)-.02, 0, .5), 2); add = add+np.where((road > .5) | (keep < .2), 0, up)
    edge = np.minimum.reduce(np.broadcast_arrays(np.arange(H)[:, None], (H-1-np.arange(H))[:, None], np.arange(W)[None], (W-1-np.arange(W))[None])); return (add*ease(edge, 0, 6)).astype("<f4"), want
MADE = (-100.0, 100.0, 5.0, 150.0)
def share(now):
    z, x = np.mgrid[:H, :W]*STEP; x, z = x+X0, z+Z0; f = now + "/rough-share.u8"
    if os.path.exists(f): return np.fromfile(f, "u1").reshape(H, W)/255.0
    if not os.path.exists(now + "/mask-wet.u8"): return 1.0
    return ease(np.maximum(np.maximum(MADE[0]-x, x-MADE[1]), np.maximum(MADE[2]-z, z-MADE[3])), -12, 0)
def paths(h, now):
    f = next((q for q in (now + "/ways.json", now + "/../ways.json", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../Build/Form/ways.json")) if os.path.exists(q)), None); far = np.full((H, W), 9.0)
    for w in json.load(open(f))["ways"] if f else []:
        p = [q for q in w["points"] if X0 < q[0] < -X0 and Z0 < q[1] < Z0+(H-1)*STEP]
        if w["width"] <= 3 and len(p) > 1: far = np.minimum(far, away([q[:2] for q in p], False)-w["width"]/2)
    return far
def masks(h, kinds, names, ring, plan, doors, now=""):
    near, _ = steepness(h, 3); is_ = lambda n: kinds == names.index(n) if n in names else np.zeros((H, W), bool); ways = np.minimum.reduce([away([p[:2] for p in w["points"]], False)-w["width"]/2 for w in plan["roads"]]); ways = np.minimum(ways, paths(h, now)) if now else ways; wall = away(ring)
    soft = lambda m, v: 1-(1-v)*np.clip(ndimage.gaussian_filter(m.astype(float), 1.5)*1.6, 0, 1); keep = 1-ease(near, 50, 60)
    keep *= soft(is_("cut"), .25)*soft(is_("bed_shallow")|is_("bed_deep"), .6)*ease(wall, .5, 3.2)
    for dx, dz, dw in doors:
        i0, i1, j0, j1 = [int(v) for v in ((dz-Z0-dw-5)/STEP, (dz-Z0+dw+5)/STEP, (dx-X0-dw-5)/STEP, (dx-X0+dw+5)/STEP)]; i0, j0 = max(i0, 0), max(j0, 0)
        if i1 > i0 and j1 > j0: z, x = np.mgrid[i0:min(i1, H), j0:min(j1, W)]*STEP; keep[i0:i1, j0:j1] *= ease(np.hypot(x+X0-dx, z+Z0-dz), dw/2+.8, dw/2+3)
    for b in plan["buildings"].values():
        a = b["turn"]; z, x = np.mgrid[:H, :W]*STEP; x = x+X0-b["at"][0]; z = z+Z0-b["at"][1]; keep *= .15+.85*ease(np.maximum(np.abs(x*math.cos(a)-z*math.sin(a))-b["size"][0]/2, np.abs(z*math.cos(a)+x*math.sin(a))-b["size"][1]/2), .3, 3)
    road = np.maximum(1-ease(ways, 0, 1.2), 1-ease(ndimage.distance_transform_edt(~is_("road"))*STEP if is_("road").any() else np.full((H, W), 9.0), 0, 1.5)); return keep, road
def layer(h, g, kinds, names, ring, plan, doors=(), now=""):
    low = lambda q, v: ndimage.gaussian_filter(q, v); m = lambda q: np.sqrt(low(q*q, 4)+1e-8); e, f = h-low(h, 1.3), g-low(g, 1.3); q = low(m(e), 1.5)/np.maximum(m(f), .003); k = np.sqrt(np.clip(1-q*q, .01, 1)); d = k*(g-h)+k*ease(q, .15, .5)*(h-low(h, 4)); a = float(os.environ.get("DETAIL_STRENGTH", .8)); keep, road = masks(h, kinds, names, ring, plan, doors, now); add = d*a*keep; add = add*(1-road)+.05*np.tanh(add*.2/.05)*road; add = np.clip(add, -1.2, 1.2)
    for _ in range(2): was = pools(h); up_ = spread(np.clip(pools(h+add)-was-.02, 0, .5)*(was < .05), 2); add = add+np.where((road > .5) | (keep < .2), 0, up_)
    edge = np.minimum.reduce(np.broadcast_arrays(np.arange(H)[:, None], (H-1-np.arange(H))[:, None], np.arange(W)[None], (W-1-np.arange(W))[None])); return (add*ease(edge, 0, 6)).astype("<f4")
def learned(h, kinds, names, ring, plan, doors, here, now=""):
    for d in (os.environ.get("DETAIL", ""), os.path.join(here, "../../Build/Learned/detail"), HOME + "/vesper-learned/detail"):
        if d and os.path.exists(d + "/grown.f32") and os.path.exists(d + "/ground.f32"): break
    else: print("no learned shapes here, rules used"); return None
    old, g = (np.fromfile(f"{d}/{n}.f32", "<f4").reshape(H, W).astype(float) for n in ("ground", "grown")); c = h-old; c = np.abs(c-ndimage.gaussian_filter(c, 8)) > .15; print("learned shapes from", os.path.abspath(d), "ground changed since on %.1f %%" % (100*c.mean())); return layer(h, h+g-old, kinds, names, ring, plan, doors, now)
if __name__ == "__main__":
    now, out = sys.argv[1], sys.argv[2]; here = os.path.dirname(os.path.abspath(__file__)); plan = json.load(open(sys.argv[3])) if len(sys.argv) > 3 else json.load(open(os.path.join(here, "../../Build/Form/plan.json")))
    names = json.loads(re.search(r"^LAND = (\[.*?\])", open(os.path.join(here, "world.py")).read(), re.M).group(1))
    h = np.fromfile(now + "/inner.f32", "<f4").reshape(H, W).astype(float); k = np.fromfile(now + "/inner-kind.u8", "u1").reshape(H, W); ring = np.loadtxt(now + "/ring.txt"); f = next((d + "/doors.places" for d in (now, now + "/..", os.path.dirname(os.path.realpath(now))) if os.path.exists(d + "/doors.places")), None); doors = [(float(q[2]), float(q[4]), float(q[7])) for q in (l.split() for l in open(f)) if len(q) > 8 and q[0] in ("door", "gate")] if f else []
    a = None if os.environ.get("RULES") else learned(h, k, names, ring, plan, doors, here, now); way = "network"
    if a is None: a, want = rough(h, k, names, ring, plan, doors); way = "rules"
    a = (a*share(now)).astype("<f4"); a.tofile(out); print("rough by", way, len(doors), "doors,", "largest %.2f lowest %.2f spread %.3f" % (a.max(), a.min(), a.std()))
