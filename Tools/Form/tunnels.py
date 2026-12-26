import json, os, subprocess, sys, tempfile
import numpy as np

def load(f):
    raw = open(f, "rb").read(12); n, m = [int(v) for v in np.frombuffer(raw, "<u4", 2, 4)]
    return np.memmap(f, "<f8", "r", 12, (n, 3)), np.memmap(f, "<i4", "r", 12 + 24 * n, (m, 3))

def main():
    r, hit, plan, mine, out = sys.argv[1:6]; mesh = r + "/open.vmsh"; P, F = load(mesh); L = []
    for row in open(r + "/open.ways"):
        q = row.split()
        if len(q) > 3 and any(k in q[0].lower() for k in ("secret", "sally", "drift", "winter", "swallow", "cellar", "trapdoor")):
            p = np.array([[float(v) for v in c.split(",")[:3]] for c in q[2:] if c.count(",") >= 2])
            if len(p) > 1: L.append((q[0], "built", 0.8, 1.4, p))
    d = json.load(open(plan))
    for q in d["passages"]:
        if not q["built"]: L.append((q["id"], "planned", q["width"], q["height"], np.array([[k[0], k[2], k[1]] for k in q["points"]], float)))
    h = json.load(open(mine))["haulage"]; L.append(("Old mine", "planned", h["width"], h["height"], np.array([[k[0], k[2], k[1]] for k in h["points"]], float)))
    rays, spots = [], []
    for i, (n, _, _, _, p) in enumerate(L):
        for a, b in zip(p, p[1:]):
            v = b - a; s = np.linalg.norm(v); flat = np.hypot(v[0], v[2])
            if s < .02: continue
            u = v / s; e = np.array([-v[2], 0, v[0]]) / flat if flat > .01 else np.array([1., 0, 0]); k = max(1, int(np.ceil(s / .25)))
            for j in range(k):
                o = a + v * j / k; spots.append((i, o, s / k, abs(v[1]) > 1.2 * flat))
                for w in (-.2, 0, .2): rays += [np.r_[o + [0, .6, 0] + e * w, 0, -1, 0], np.r_[o + [0, .6, 0] + e * w, 0, 1, 0]]
                for y in (.4, .8, 1.2): rays += [np.r_[o + [0, y, 0], e], np.r_[o + [0, y, 0], -e]]
                rays += [np.r_[o + [0, .6, 0], u], np.r_[o + [0, 1., 0], u]]
    with tempfile.TemporaryDirectory() as box:
        R = np.array(rays, "<f4"); R.tofile(box + "/r"); subprocess.run([hit, mesh, box + "/r", box + "/o"], check=True); f = np.fromfile(box + "/o", "<i4")
    t = np.full(len(f), 1e3); back = np.zeros(len(f), bool); g = f >= 0; T = np.asarray(P)[np.asarray(F)[f[g]]]; N = np.cross(T[:, 1] - T[:, 0], T[:, 2] - T[:, 0]); q = (N * R[g, 3:]).sum(1)
    t[g] = (N * (T[:, 0] - R[g, :3])).sum(1) / np.where(abs(q) < 1e-12, 1e-12, q); back[g] = q > 0
    t, back = t.reshape(-1, 14), back.reshape(-1, 14); text = []
    for i, (n, kind, wide, high, p) in enumerate(L):
        k = [j for j, s in enumerate(spots) if s[0] == i]; o = np.array([spots[j][1] for j in k]); step = np.array([spots[j][2] for j in k]); steep = np.array([spots[j][3] for j in k]); a, b = t[k], back[k]
        solid = b[:, 3] & b[:, 2]; tall = (a[:, [0, 2, 4]] + a[:, [1, 3, 5]]).max(1); gap = a[:, 2] - .6
        width = np.minimum.reduce([a[:, 6] + a[:, 7], a[:, 8] + a[:, 9], a[:, 10] + a[:, 11]]) if high >= 1.4 else a[:, 6] + a[:, 7]
        shut = np.minimum(a[:, 12], a[:, 13]) < step; sky = a[:, 3] > 500; dig = ~solid & ~sky
        text.append(f"{n} [{kind}] {step.sum():.0f} m, wanted {wide} x {high}: in solid rock {step[solid].sum():.0f} m, open air {step[sky & ~solid].sum():.0f} m, passage {step[dig].sum():.0f} m")
        if dig.sum() < 3 or solid.mean() > .8: continue
        def worst(name, bad, val, low=True):
            bad = bad & dig
            if not bad.any(): return
            c = np.flatnonzero(bad); parts = np.split(c, np.flatnonzero(np.diff(c) > 4) + 1)
            text.append(f"   {name}: {step[bad].sum():.1f} m in {len(parts)} places: " + "; ".join(f"({o[z[m], 0]:.1f}, {o[z[m], 1]:.1f}, {o[z[m], 2]:.1f}) {val[z[m]]:.2f} over {step[z].sum():.1f}" for z in parts for m in [int(np.argmin(val[z]) if low else np.argmax(val[z]))])[:900])
        text.append(f"   middle width {np.median(width[dig]):.2f}, middle height {np.median(tall[dig]):.2f}")
        worst("narrower than wanted", width < wide - .03, width); worst("lower than wanted", tall < high - .03, tall); worst("line off the floor by 0.3 or more", (abs(gap) > .3) & ~steep, abs(gap), False); worst("way ahead closed", shut & ~steep, np.minimum(a[:, 12], a[:, 13]))
        if solid.any(): c = np.flatnonzero(solid); text.append("   line in rock at: " + "; ".join("(%.1f, %.1f, %.1f)" % tuple(o[z[0]]) for z in np.split(c, np.flatnonzero(np.diff(c) > 1) + 1))[:500])
    open(out, "w").write("\n".join(text) + "\n"); print("\n".join(text))

if __name__ == "__main__": main()
