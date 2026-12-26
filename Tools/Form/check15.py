import sys, json, pickle, numpy as np
from relief15 import *
part = sys.argv[1]; q = pickle.load(open("r15.pickle", "rb")); l, H, h, y, ruts = q["l"], q["H"], q["h"], np.load("ground.npy").astype(float), q["ruts"]; job = json.load(open("r15.json")); l.job = job; F = lambda n: np.fromfile(n, "<f4").reshape(l.nz, l.nx).astype(float)
def line(p, off=0): p = dense(np.array([[float(v) for v in a[:2]] for a in p]), .1); t = np.gradient(p, axis=0); t /= np.hypot(*t.T)[:, None] + 1e-9; p = p + np.c_[-t[:, 1], t[:, 0]] * off; return p, (abs(p[:, 0]) < 254) & (p[:, 1] > -310) & (p[:, 1] < 262)
if part == "ways":
    X, Z = np.meshgrid(l.x, l.z); bad = 0; high = [0, 0]; over = []
    def way(name, pts, wide, limit):
        global bad; r = [0, 0, 0, 0, 0.]; at_ = up_ = None; n = [0, 0]
        for o in ((0,) if wide <= 1.3 else np.linspace(-wide / 2, wide / 2, 5)):
            p, m = line(pts, o)
            if m.sum() < 60: continue
            for k, g in enumerate((l.h00, h)):
                v = l.at(g, *p.T) + (ruts(*p.T) if k else 0); s = np.abs(v[5:] - v[:-5]) * (m[5:] & m[:-5]); n[k] += nd.label(s > limit)[1]
                if s.max() > r[k]: r[k] = s.max(); at_ = p[s.argmax()].round(1).tolist() if k else at_
                e = np.abs(nd.uniform_filter1d(v, 11)[40:] - nd.uniform_filter1d(v, 11)[:-40]) / 4 * (m[40:] & m[:-40])
                if e.max() > r[2 + k]: r[2 + k] = e.max(); up_ = p[e.argmax()].round(1).tolist() if k else up_
            r[4] = max(r[4], np.abs(l.at(y, *p.T) - l.at(l.h00, *p.T))[m].max())
        high[0] += n[0]; high[1] += n[1]
        if r[0]:
            worse = r[1] > max(limit, r[0] + .03) or r[3] > r[2] + .02; bad += worse
            if worse or r[1] > limit or "lane" in name and wide > 2 or name in ("beacon-path", "terrace-edge", "pass-road", "crown-road"): print("  %-28s step %.2f -> %.2f (over limit %d -> %d) at %s  slope %.1f -> %.1f %% at %s moved %.2f %s" % (name[:28], r[0], r[1], n[0], n[1], at_, r[2] * 100, r[3] * 100, up_, r[4], "WORSE" if worse else ""), flush=True)
    c = dense(job["roads"][0]["line"], .05); t = np.gradient(c, axis=0); t /= np.hypot(*t.T)[:, None]
    for o in (-1.6, -.725, 0, .725, 1.6): p = c + np.c_[-t[:, 1], t[:, 0]] * o; v = l.at(h, *p.T) + ruts(*p.T); a = l.at(l.h00, *p.T); f = lambda v, n: 100 * np.abs(v[n:] - v[:-n]).max() / n / .05; print("  crown road %.2f from the middle: end %.2f, steepest per .25 m %.1f, per 1 m %.1f, per 3 m %.1f %% (before %.1f %.1f %.1f)" % (o, v[-1], f(v, 5), f(v, 20), f(v, 60), f(a, 5), f(a, 20), f(a, 60)))
    for w in l.load("ways")["ways"]: way(w["id"], w["points"], 1.2, .45) if len(w["points"]) > 1 else None
    print("ways: places over limit %d -> %d" % tuple(high)); high = [0, 0]
    for w in l.load("lanes")["lines"]: way("lane " + w["id"], w["points"], w["width_m"], .18 if w["width_m"] > 3 else .45) if len(w["points"]) > 1 else None
    print("lanes: places over limit %d -> %d" % tuple(high), "worse in all:", bad)
    for s in l.load("stands")["stands"]:
        u, v = s["at"][0], s["at"][-1]
        if abs(u) < 252 and -308 < v < 258:
            m = np.hypot(X - u, Z - v) < 3.5; d = np.abs(y - l.h00)[m].max()
            if d > .02: print("  stand", s.get("id", s.get("name")), (u, v), "moved %.2f" % d, "fall %.2f -> %.2f" % (np.ptp(l.h00[m]), np.ptp(y[m])))
    for w in l.load("front")["ditches"]:
        p, m = line(w["line"])
        if m.sum() > 20: print("  trench", w.get("id", ""), "moved %.2f" % np.abs(l.at(y, *p.T) - l.at(l.h00, *p.T))[m].max())
    fl = nd.maximum_filter(H["assault"], 1) > .5; step = lambda g: np.maximum(np.abs(g[2:, 1:-1] - g[:-2, 1:-1]), np.abs(g[1:-1, 2:] - g[1:-1, :-2])) > .45; f = fl[1:-1, 1:-1] & (H["stream"][1:-1, 1:-1].astype(float) > 1.5) & (H["rock"][1:-1, 1:-1] > 1); s0, s1 = step(l.h00) & f, step(y) & f; b = np.argwhere(s1 & ~nd.binary_dilation(s0, iterations=3)); print("assault ground over .45 per .5 m: %.1f -> %.1f m2" % (s0.sum() / 16, s1.sum() / 16), "new", len(b) / 16, [(round(float(l.x[j + 1]), 1), round(float(l.z[i + 1]), 1)) for i, j in b[::max(1, len(b) // 12)]])
    r = ruts(X.ravel(), Z.ravel()); print("ruts deepest %.2f, rut m %d" % (-r.min(), sum((d > .02).sum() for d in ruts.d) * .25 / 2))
    d = np.abs(y - l.h00)
    for x, z, r in job["keeps"]: print("  mouth", (x, z), "moved within 6 m %.3f" % d[np.hypot(X - x, Z - z) < 6].max())
    e = np.minimum(np.minimum(X + 256, 256 - X), Z + 312); print("edge strip 28 m moved %.4f, south edge %.4f, at 2 m %.3f, at 8 m %.3f" % (d[(e < 28) & (Z < 249)].max(), d[-1].max(), d[Z > 262].max(), d[Z > 256].max())); print("moved: median %.2f, over .5 m %.1f %%, over 1 m %.1f %%" % (np.median(d), (d > .5).mean() * 100, (d > 1).mean() * 100), {k: round(v, 1) for k, v in q["info"].items()})
if part == "ends":
    box = l.box; net = q["net"]; loose = []; ends = {}; allp = np.concatenate([v for _, v, w in net]); who = np.concatenate([np.full(len(v), i) for i, (_, v, w) in enumerate(net)]); tree = cKDTree(allp)
    for i, (small, xy, d) in enumerate(net):
        on = np.flatnonzero(d > .06)
        if not len(on): ends["never cut"] = ends.get("never cut", 0) + 1; continue
        e = xy[on[-1]]; tail = d[on[-1] - min(12, on[-1] - on[0]):on[-1] + 1]; near = lambda a: float(l.at(a.astype(float), *e)[0]); o = any(who[j] != i for j in tree.query_ball_point(e, 1.5)); lim = min(e[0] - box[0], box[1] - e[0], e[1] - box[2], box[3] - e[1]); w = "stream" if near(H["stream"]) < 4 else "way" if near(H["way"]) < 3.5 or near(H["lane"]) < 1 else "other channel" if o else "edge" if lim < 38 else "fades out" if tail.max() < .12 or d.max() > 3 * d[on[-1]] else "held ground" if near(H["firm"]) > .02 or near(H["k"]) > .3 else "AIR"; ends[w] = ends.get(w, 0) + 1
        if w == "AIR": loose.append((small, e.round(1).tolist(), round(float(d.max()), 2)))
    print("channel ends", ends, len(loose), loose[:30])
if part == "dam":
    P = l.load("plan"); W = l.load("ways")["ways"]; G = {"r14": l.h00, "r15": y}; at = lambda g, x, z: l.at(g, np.ravel(x), np.ravel(z)).reshape(np.shape(x))
    def posts(k, gap=3.):
        w = P["walls"][str(k)]; o = []
        for i, v in enumerate(w["walk"]): a, b = np.array(w["line"][i][:2]), np.array(w["line"][i + 1][:2]); n = int(np.hypot(*(b - a)) / gap) + 1; o += [(*(a + (b - a) * s), v + 1.65) for s in np.linspace(0, 1, n)]
        return o
    def seen(g, ps, tx, tz, up):
        ty = at(g, tx, tz) + up; a = np.zeros(len(tx), bool)
        for X, Z, Y in ps: n = int(np.hypot(tx - X, tz - Z).max() / .4); f = np.linspace(.03, .997, n)[:, None]; a |= (at(g, X + (tx - X) * f, Z + (tz - Z) * f) < Y + (ty - Y) * f).all(0)
        return a
    gx, gz = [v.ravel() for v in np.meshgrid(np.arange(-34.5, -5, 1), np.arange(181.5, 211, 1))]; wx, wz = [v.ravel() for v in np.meshgrid(np.arange(51.5, 61, 1), np.arange(-176.5, -167, 1))]; lane = dense([p[:2] for p in next(w for w in W if w["id"] == "sunk-lane")["points"]], 1.); south = [p for k in P["walls"] for p in posts(k) if p[1] > -12]
    for n, g in G.items(): rp = [(-127, -113, at(g, np.array([-127.]), np.array([-113.]))[0] + 1.65)]; print(n, "dam seen: wall %.1f %% ridge %.1f %%; wood seen from north wall %.0f %%" % (seen(g, posts(0), gx, gz, 1.05).mean() * 100, seen(g, rp, gx, gz, 1.05).mean() * 100, seen(g, posts(3), wx, wz, 1.05).mean() * 100), "; lane hidden m of", len(lane), ":", *((~seen(g, south, lane[:, 0], lane[:, 1], u)).sum() for u in (.6, 1., 1.6)))
if part == "sight":
    from multiprocessing import Pool
    A0 = l.h00[::2, ::2]; A1 = y[::2, ::2]; P = l.load("plan"); eyes = []
    for w in P["walls"].values():
        for i, v in enumerate(w["walk"]):
            if i + 1 >= len(w["line"]): break
            a, b = np.array(w["line"][i][:2], float), np.array(w["line"][i + 1][:2], float); k = int(np.hypot(*(b - a)) / 5) + 1; eyes += [(*(a + (b - a) * s), v + 1.65) for s in np.linspace(0, 1, k)]
    eyes = np.unique(np.round(eyes, 1), axis=0); tx, tz = [v.ravel() for v in np.meshgrid(np.arange(-226, 227, 2.), np.arange(-282, 262, 2.))]; g = lambda a, x, z: nd.map_coordinates(a, [(z + 312) * 2, (x + 256) * 2], order=1, mode="nearest", output=np.float32, prefilter=False)
    def low(j):
        a, es = j; a = (A0, A1)[a].astype("f4"); o = np.full(len(tx), 99., "f4"); ty = g(a, tx, tz); f = np.r_[np.linspace(.03, .8, 90), np.linspace(.81, .998, 90)][:, None].astype("f4")
        for X, Z, Y in es: v = g(a, (X + (tx - X) * f).ravel(), (Z + (tz - Z) * f).ravel()).reshape(180, -1); o = np.minimum(o, np.maximum(((v - Y) / f + Y).max(0) - ty, 0))
        return o
    n = 8; job_ = [(a, eyes[i::n]) for a in (0, 1) for i in range(n)]
    with Pool(8) as p: r = p.map(low, job_, 1)
    A, B = np.min(r[:n], 0), np.min(r[n:], 0); d = np.minimum(B, 3) - np.minimum(A, 3); print("eyes", len(eyes), "sight: hidden ground (over .6 m) %.1f -> %.1f %%, standing man hidden %.1f -> %.1f %%; places over .5 m apart %.2f %%" % ((A > .6).mean() * 100, (B > .6).mean() * 100, (A > 1.7).mean() * 100, (B > 1.7).mean() * 100, (abs(d) > .5).mean() * 100)); xs, zs = np.unique(tx), np.unique(tz); s = d.reshape(len(zs), len(xs)); out = []
    for sg in (1, -1):
        lab, k = nd.label(s * sg > .5)
        for j in range(1, k + 1): b = np.argwhere(lab == j); out.append((len(b) * 4, float(xs[b[:, 1]].mean().round(1)), float(zs[b[:, 0]].mean().round(1)), float(s[lab == j].mean().round(2))))
    out.sort(reverse=True); open("sight.txt", "w").write("area m2, x, z, more hidden + / less -\n" + "\n".join("%d %.1f %.1f %+.2f" % v for v in out)); print("spots", len(out), "largest", out[:14]); np.save("sight.npy", s)
if part == "mesh":
    import mesh15
    P, T, K, G = mesh15.load("land.vmsh"); P0, T0, K0, G0 = mesh15.load(job["mesh"]); print("open or doubled", mesh15.sound(T), "triangles", len(T0), "->", len(T), "file MB %.1f -> %.1f" % ((12 + 24 * len(P0) + 29 * len(T0)) / 1e6, (12 + 24 * len(P) + 29 * len(T)) / 1e6)); c, c0 = P[T].mean(1), P0[T0].mean(1); far = lambda P, T, c: np.unique(np.sort(P[T[c[:, 2] > 264.01]].reshape(-1, 9).round(5), 1), axis=0); a, b = far(P, T, c), far(P0, T0, c0); print("beyond z 264 the same:", a.shape == b.shape and bool((a == b).all()), len(b))
    inn = lambda c: (abs(c[:, 0]) < 256) & (c[:, 2] > -312) & (c[:, 2] < 264); areas = {"west slope": (-256, -90, -110, 264), "north": (-256, 256, -312, -110), "castle and wards": (-90, 90, -110, 4), "front field": (-90, 92, 4, 206), "valley floor south": (-90, 92, 206, 264), "farm, mill and east": (92, 256, -110, 264)}
    n = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]); print("flat triangles (area under 1e-5):", int((np.linalg.norm(n, axis=1) < 2e-5).sum()), "before", int((np.linalg.norm(np.cross(P0[T0[:, 1]] - P0[T0[:, 0]], P0[T0[:, 2]] - P0[T0[:, 0]]), axis=1) < 2e-5).sum()))
    for k, (a, b, u, v) in areas.items(): f = lambda c: int(((c[:, 0] >= a) & (c[:, 0] < b) & (c[:, 2] >= u) & (c[:, 2] < v)).sum()); p, r = f(c0), f(c); print("  %-22s %7d -> %7d triangles, %.1f -> %.1f MB, %.1f per m2" % (k, p, r, p * 41 / 1e6, r * 41 / 1e6, r / (b - a) / (v - u)))
    print("  outside the frame", int((~inn(c0)).sum()), int((~inn(c)).sum())); md = l.near(l.up(np.zeros((l.nz, l.nx))) * 0) if 0 else None; m = np.interp(0, [0, 1], [0, 1]); d = l.at(H["men"].astype(float), c[:, 0], c[:, 2]); i = inn(c)
    for a, b in ((-99, 8), (8, 20), (20, 999)): j = i & (d > a) & (d <= b); print("  band", a, b, int(j.sum()), "m2", round(float(((H["men"] > a) & (H["men"] <= b)).sum() / 16)))
    f = i & (np.abs(n[:, 1]) > .3 * np.linalg.norm(n, axis=1)); e = np.abs(c[f, 1] - l.at(h, c[f, 0], c[f, 2]) - ruts(c[f, 0], c[f, 2])); free = l.at(H["k"].astype(float), c[f, 0], c[f, 2]) < .3; e = e[free]; print("mesh against the ground: median %.3f, 99 %% %.3f, over .3 m %.2f %%" % (np.median(e), np.quantile(e, .99), (e > .3).mean() * 100))
