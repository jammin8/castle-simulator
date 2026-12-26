import json, os, subprocess, sys
import numpy as np, manifold3d as m
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import crag_rib as R
RING = [(113.4, 13.4), (112.6, 16), (113.2, 18.6), (112.3, 21.5), (113.0, 24.4), (112.5, 27.2), (113.1, 30.2), (115.5, 31.2), (119, 30.6), (121.6, 28), (122, 24), (121.6, 20), (119.8, 16.5), (117, 13.6)]
BOX = (106, 128, 7, 37)
def main():
    now, new, land, out, h = sys.argv[1:6]; os.makedirs(new, exist_ok=True); t = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); w = (slice(1240, 1420), slice(1410, 1560)); z, x = np.mgrid[w[0], w[1]] * 0.25; x -= 256; z -= 312; b = t[w].astype(float); d, _, _, _ = R.off(x, z, RING + RING[:1]); d = np.where(R.within(x, z, RING), d, -d); d1 = d - 0.25 - 0.4 * R.noise(x / 2.1, z / 2.1, 41); top = 3.5 + 0.30 * (x - 113) + 0.10 * (z - 22) + 0.7 * R.noise(x / 3.0, z / 3.0, 42) - 1.3 * R.smooth(5.5, 8.5, np.abs(z - 22)); H = np.maximum(b, np.minimum(top, b + 5.5 * np.maximum(0, d1) + 0.8 * R.smooth(0, 0.25, d1))); A = t.copy(); A[w] = H; E = np.full(t.shape, -20, "<f4"); E[w] = np.clip(d + 1.45, -20, 20); A.astype("<f4").tofile(new + "/body-h.f32"); E.tofile(new + "/body-e.f32")
    for f in os.listdir(now):
        if not os.path.exists(new + "/" + f): os.symlink(os.path.realpath(now + "/" + f), new + "/" + f)
    with open(out + ".txt", "w") as f:
        for q in json.load(open(land + "/rock.json"))["beds"]: f.write(f"pack {q['base']} {q['thick']} {q['hard']}\n")
        f.write("frame " + " ".join(map(str, BOX)) + "\n")
    tool = os.path.join(os.path.dirname(out), "crag-tool-deep"); subprocess.run([tool, new, land, out + ".txt", out + "-raw", *map(str, BOX), h, "1.15", "0.6"], check=True, env={**os.environ, "CRAG_BODY": new, "CRAG_DEEP": "-6.5", "FORM_THREADS": "4"})
    for e in ("-cut.vmsh", "-chips.vmsh", "-keep.u8", "-rim.f32"): os.replace(out + "-raw" + e, out + e)
    open(out + "-work.txt", "w").close(); import crag_ways as W; P, F, K = W.read(out + "-raw.vmsh"); s, kinds = R.solid(m, P, F, K); rng = np.random.default_rng(9); air = []; v = 15.6; spots = []
    while v < 29.2:
        n = v + rng.uniform(1.0, 2.2); mid = (v + n) / 2; full = float(np.clip(min(mid - 14.9, 29.6 - mid) / 1.9, 0.35, 1)); back = 114.6 + 4.7 * full + rng.uniform(-0.5, 0.4); roof = -1.85 + 3.0 * full + (rng.choice([-0.32, 0.0, 0.0, 0.05]) if full == 1 else 0); floor = -1.8 - 0.02 * (mid - 22); lean = rng.uniform(-0.3, 0.3); pts = []
        for q, e in ((v - 0.03, -1), (n + 0.03, 1)):
            for a, lo, hi in ((109.5, floor - 0.1, roof - 0.15), (114.0, floor, roof), (back + 0.5 * lean * e - 0.5, floor + 0.08, roof - 0.35), (back + 0.5 * lean * e, floor + 0.5, roof - 0.9)): pts += [(a, lo, q), (a, max(hi, lo + 0.3), q)]
        air.append(m.Manifold.hull_points(np.array(pts, np.float32))); g = lambda x, z: float(b[np.clip(int(round((z + 312) * 4)) - 1240, 0, 179), np.clip(int(round((x + 256) * 4)) - 1410, 0, 149)]); air.append(m.Manifold.hull_points(np.array([(x_, y_, q) for q in (v - 0.03, n + 0.03) for x_, y_ in ((110.0, g(110.8, q) + 0.1), (112.6, min(g(112.6, q), floor) + 0.05), (114.3, floor), (114.3, roof - 0.1), (110.0, roof - 0.1))], np.float32))); spots.append((mid, back, floor, roof)); v = n
    a = m.Manifold.batch_boolean(air, m.OpType.Add).as_original(); R.save(m, s - a, {**kinds, a.original_id(): 0}, out + ".vmsh"); P, F, _ = W.read(out + ".vmsh"); road = np.array([[112, 0, 14], [121, 0, 31]]); rays = W.Rays(P, F, road); T = lambda x, z: float(t[int(round((z + 312) * 4)), int(round((x + 256) * 4))]); held = []
    for z in np.arange(16, 28.6, 0.5):
        row = [rays.hits(x, z) for x in np.arange(114.2, 118.4, 0.5)]; held.append(float(np.mean([len(q) and bool((q > 0.0).any()) for q in row]))); 
    print("roof over the floor, share by metre along z 16 to 28:", [round(v, 2) for v in held[::2]], "all", round(float(np.mean(held)), 2)); thick = [q[-1] - q[q > 0][0] for z in np.arange(16.5, 28, 1) for q in [rays.hits(115.5, z)] if len(q) and (q > 0).any()]; print("roof thickness at x 115.5:", [round(float(v), 1) for v in thick]); chips = open(out + "-chips.vmsh", "rb").read(); C, G, _ = W.read(out + "-chips.vmsh"); n0, t0 = np.frombuffer(chips, "<u4", 2, 4); tag = np.frombuffer(chips, "<i4", int(t0), 12 + 24 * int(n0) + 13 * int(t0)); kind = np.frombuffer(chips, "u1", int(t0), 12 + 24 * int(n0) + 12 * int(t0)); keep = np.ones(len(G), bool)
    for g in np.unique(tag):
        q = C[np.unique(G[tag == g])]; c = q.mean(0); keep[tag == g] = not (c[0] < 120 and c[1] < 1.9)
    f = G[keep]; open(out + "-chips.vmsh", "wb").write(b"VMSH" + np.array([len(C), len(f)], "<u4").tobytes() + C.tobytes() + f.tobytes() + kind[keep].tobytes() + tag[keep].tobytes()); print("stones", len(np.unique(tag)), "left", len(np.unique(tag[keep])))
if __name__ == "__main__": main()
