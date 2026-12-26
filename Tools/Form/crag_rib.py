import json, os, subprocess, sys
import numpy as np
from scipy import ndimage as nd
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import plan
SPOT = json.load(open(os.path.join(HERE, "../../Build/Form/east-lane-12.json")))
RIB = [(6.5, -57.0)] + [tuple(p) for p in SPOT["rib"]][:-1] + [(15.8, -54), (16.0, -57.0)]
CREST = [(11.5, -56, 20.6), (11.5, -52, 19.6), (12.4, -47.6, 19.3), (14.5, -45.4, 20.0), (18.5, -41, 19.1), (21.5, -37, 18.5), (23.8, -33, 17.9), (24.8, -30.2, 17.5)]
CUT = [(3, -48.2, 17.2), (7, -48.6, 17.5), (11.5, -48.9, 18.1), (16, -49.4, 17.6), (20, -49.5, 17.2)]
STAIR = [(8.8, -46.9, 17.74), (12, -44.6, 19.0), (15.5, -42.8, 19.3), (18.5, -40.8, 18.9), (21.9, -38.6, 18.35), (22.6, -40.2, 18.2), (22.8, -43.6, 17.1)]
SEATS = [((11.0, 13.0), (-42.75, -40.05), 14.0), ((11.0, 13.35), (-42.75, -40.05), 15.9), ((24.6, 27.0), (-43.0, -40.2), 16.9)]
BENCH = [((8.9, 14.9), (-55.7, -51.4), 18.7), ((9.1, 14.7), (-51.45, -51.0), 18.5), ((9.3, 14.5), (-51.05, -50.5), 18.3)]
BOX = (1, 33, -62, -24)
def off(x, z, line):
    d = np.full(np.shape(x), 99.0); y = np.zeros(np.shape(x)); s = np.zeros(np.shape(x)); n = np.zeros(np.shape(x), int); run = 0
    for i, (a, b) in enumerate(zip(line, line[1:])):
        dx, dz = b[0] - a[0], b[1] - a[1]; l = np.hypot(dx, dz); t = np.clip(((x - a[0]) * dx + (z - a[1]) * dz) / l ** 2, 0, 1); e = np.hypot(x - a[0] - t * dx, z - a[1] - t * dz); k = e < d
        d = np.where(k, e, d); s = np.where(k, run + t * l, s); n = np.where(k, i, n); run += l
        if len(a) > 2: y = np.where(k, a[2] + t * (b[2] - a[2]), y)
    return d, y, s, n
def within(x, z, ring):
    hit = np.zeros(np.shape(x), bool)
    for (a, b), (c, d) in zip(ring, ring[1:] + ring[:1]): hit ^= ((b > z) != (d > z)) & (x < (c - a) * (z - b) / (d - b + 1e-12) + a)
    return hit
def smooth(a, b, v): t = np.clip((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def noise(x, z, seed):
    q = np.random.default_rng(seed).uniform(-1, 1, (64, 64)); return nd.map_coordinates(q, [np.asarray(z) % 63, np.asarray(x) % 63], order=3, mode="grid-wrap")
def shape(x, z, base):
    d, _, s, n = off(x, z, RIB + RIB[:1]); d = np.where(within(x, z, RIB), d, -d); lane = (n >= 10) & (n <= 15)
    one, two = x * 0.848 + z * 0.530, -x * 0.530 + z * 0.848; wave = np.floor(one / 1.9 + 0.6 * noise(two / 5, one / 5, 3)); jag = noise(wave * 7.3 + 0.5, wave * 3.1, 4)
    soft = smooth(-0.6, 0.6, nd.gaussian_filter(np.where(lane, -1.0, 1.0), 3)); back = 0.28 + 0.22 * noise(x / 1.6, z / 1.6, 5) * (1 - soft); d1 = d - np.where(lane, np.maximum(back + 0.12, 0.25), 0.05 - 0.55 * jag * soft)
    c, y, _, _ = off(x, z, CREST); near = np.array(CREST); t = np.linspace(0, 1, 40); pts = np.concatenate([a[:2] + (b[:2] - a[:2]) * t[:, None] for a, b in zip(near, near[1:])]); from scipy.spatial import cKDTree
    _, i = cKDTree(pts).query(np.c_[x.ravel(), z.ravel()]); dx, dz = x - pts[i, 0].reshape(x.shape), z - pts[i, 1].reshape(x.shape); dip = 0.153 * x - 0.133 * z
    top = y - 0.153 * dx + 0.133 * dz + 0.22 * noise(x / 2.4, z / 2.4, 6) - 0.05 * c; q = (top + dip) / 0.62; f = np.floor(q); top = 0.62 * (f + smooth(0.55, 1.0, q - f)) - dip + 0.12
    top = np.where(z < -50.5, np.maximum(base + 0.05, np.minimum(top, base + 1.2)), top); ground = np.minimum(base, 17.3 + 9 * (z < -50)); h = np.minimum(top, ground + 6.5 * np.maximum(0, d1) + 0.9 * smooth(0, 0.2, d1))
    p, w, _, _ = off(x, z, STAIR); h = np.where(d > 0.05, h * smooth(0.55, 1.1, p) + (w + 0.06) * (1 - smooth(0.55, 1.1, p)), h)
    p, w, _, _ = off(x, z, CUT); m = smooth(1.9, 2.2, p); h = np.where(d > -0.2, h * m + w * (1 - m), h)
    return d, np.where(d1 > 0, np.maximum(h, base), base), d + np.where(lane, 1.05, 1.35)
def ground(now, new):
    os.makedirs(new, exist_ok=True); t = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); z, x = np.mgrid[0:2305, 0:2049] * 0.25; x -= 256; z -= 312; lane = [(p[0], p[2], p[1] if p[1] is not None else 14.95) for p in SPOT["lane"]]
    w = (slice(1000, 1160), slice(1020, 1160)); X, Z = x[w], z[w]; b = t[w].astype(float); d, y, _, _ = off(X, Z, lane); m = 1 - np.where(X < np.interp(-Z, [18.5, 31.6, 35.5, 43.5], [29.6, 29.4, 27.9, 28.0]), smooth(2.4, 3.4, d), smooth(1.7, 3.6, d)); b = b * (1 - m) + (y - 0.06) * m
    t[w] = b; t.tofile(new + "/top.f32"); n = np.fromfile(now + "/inner.f32", "<f4").reshape(1153, 1025); k = np.zeros_like(n, bool); k[500:580, 510:580] = True; n = np.where(k, t[::2, ::2], n); n.astype("<f4").tofile(new + "/inner.f32")
    for f in os.listdir(now):
        if f not in ("top.f32", "inner.f32") and not os.path.exists(new + "/" + f): os.symlink(os.path.realpath(now + "/" + f), new + "/" + f)
    d, h, e = shape(X, Z, b); H = t.copy(); H[w] = h; E = np.full(t.shape, -20, "<f4"); E[w] = np.clip(e, -20, 20); H.astype("<f4").tofile(new + "/body-h.f32"); E.tofile(new + "/body-e.f32"); return t
def box(m, xs, zs, y, high=6.0, lean=0.06):
    a = [(x + sx * lean * k, y + high * k, z + sz * lean * k) for k in (0, 1) for x, sx in zip(xs, (-1, 1)) for z, sz in zip(zs, (-1, 1))]; return m.Manifold.hull_points(np.array(a, np.float32))
def tools(m):
    out = [box(m, *b) for b in BENCH + SEATS]; q = np.array(STAIR); s = np.r_[0, np.cumsum(np.hypot(*np.diff(q[:, :2], axis=0).T))]; at = lambda v: np.array([np.interp(v, s, q[:, k]) for k in range(3)]); rng = np.random.default_rng(12); v = 0.0; y = q[0, 2]; low = []
    while v < s[-1]:
        n = v + 0.1
        while n < s[-1] and abs(at(n)[2] - at(v)[2]) < 0.17 and n - v < 1.3: n += 0.02
        a, b = at(v - 0.02), at(min(n, s[-1]) + 0.02); t = (b - a)[:2] / np.hypot(*(b - a)[:2]); o = np.array([-t[1], t[0]]); y = round(min(at(v)[2], at(n)[2]) + 0.17 * (at(n)[2] > at(v)[2]), 3); half = 0.57 + rng.uniform(0, 0.05); p = []
        for k in (0, 1):
            for c, e in ((a, -1), (b, 1)):
                for side in (-1, 1): r = c[:2] + o * side * (half + 0.10 * k) + t * e * 0.01; p.append((r[0], y + rng.uniform(-0.012, 0.012) * (1 - k) + 3.0 * k, r[1]))
        out.append(m.Manifold.hull_points(np.array(p, np.float32))); low.append((round(float((a[0] + b[0]) / 2), 2), round(float((a[1] + b[1]) / 2), 2), y)); v = n
    return out, low
def guard(m, now):
    t = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049); out = []
    for i, (a, b) in enumerate(zip(RIB, RIB[1:])):
        if min(a[1], b[1]) < -50.1: continue
        a, b = np.array(a), np.array(b); l = np.hypot(*(b - a)); u = (b - a) / l; o = np.array([-u[1], u[0]]); o = -o if within(*(((a + b) / 2 + o * 0.05)[:, None]), RIB)[0] else o; far = 0.18 if 10 <= i <= 15 else 0.78; n = int(np.ceil(l / 0.5))
        for k in range(n):
            p, q = a + u * (l * k / n - 0.02), a + u * (l * (k + 1) / n + 0.02); c = [r + o * w for r in (p, q) for w in (far, far + 1.6)]; y = max(t[int(round((r[1] + 312) * 4)), int(round((r[0] + 256) * 4))] for r in c) + 0.12; out.append(m.Manifold.hull_points(np.array([(r[0], v, r[1]) for r in c for v in (y, 26)], np.float32)))
    return out
def solid(m, P, F, K):
    order = np.argsort(K, kind="stable"); F, K = F[order], K[order]; kinds, first = np.unique(K, return_index=True); base = m.Manifold.reserve_ids(len(kinds)); ids = [base + i for i in range(len(kinds))]
    return m.Manifold(m.Mesh64(P, F.astype("u8"), run_index=(np.r_[first, len(K)] * 3).astype("u8"), run_original_id=np.array(ids, np.uint32))), dict(zip(ids, kinds.tolist()))
def save(m, r, names, dst, single=True, fine=0.002):
    r = r.simplify(fine) if fine else r; parts = r.decompose() if single else [r]; g = max(parts, key=lambda p: p.volume()).to_mesh64(); print("saved", r.status().name, len(g.tri_verts), "triangles, loose pieces dropped", len(parts) - 1); f = np.asarray(g.tri_verts).astype("<i4"); p = np.asarray(g.vert_properties)[:, :3]; q = np.zeros(len(f), "u1"); ri = np.asarray(g.run_index) // 3
    for a, c, i in zip(ri, ri[1:], g.run_original_id): q[int(a):int(c)] = names[int(i)]
    w = np.arange(len(p)); w[np.asarray(g.merge_from_vert).astype(int)] = np.asarray(g.merge_to_vert).astype(int); f = w[f]; used, f = np.unique(f, return_inverse=True); f = f.reshape(-1, 3); p = p[used]
    with open(dst, "wb") as o: o.write(b"VMSH" + np.array([len(p), len(f)], "<u4").tobytes() + p.astype("<f8").tobytes() + f.astype("<i4").tobytes() + q.tobytes() + np.zeros(len(f), "<i4").tobytes())
def carve(src, dst, now):
    import manifold3d as m
    b = open(src, "rb").read(); n, t = np.frombuffer(b, "<u4", 2, 4); o = 12; P = np.frombuffer(b, "<f8", 3 * n, o).reshape(-1, 3); o += 24 * int(n); F = np.frombuffer(b, "<i4", 3 * t, o).reshape(-1, 3); K = np.frombuffer(b, "u1", t, o + 12 * int(t))
    s, names = solid(m, P, F, K); air, steps = tools(m); air = m.Manifold.batch_boolean(air, m.OpType.Add).as_original(); trim = m.Manifold.batch_boolean(guard(m, now), m.OpType.Add).as_original(); save(m, s - air - trim, {**names, air.original_id(): 17, trim.original_id(): 0}, dst)
    json.dump(dict(stair=steps, width=1.14, seats=SEATS, bench=BENCH, cut=CUT), open(dst[:-5] + "-steps.json", "w"))
def sweep(path):
    b = open(path, "rb").read(); n, t = np.frombuffer(b, "<u4", 2, 4); o = 12; P = np.frombuffer(b, "<f8", 3 * n, o).reshape(-1, 3); o += 24 * int(n); F = np.frombuffer(b, "<i4", 3 * t, o).reshape(-1, 3); K = np.frombuffer(b, "u1", t, o + 12 * int(t)); G = np.frombuffer(b, "<i4", t, o + 13 * int(t))
    x, z = P[:, 0], P[:, 2]; lane = [(p[0], p[2]) for p in SPOT["lane"]]; bad = (off(x, z, CUT)[0] < 1.85) | (off(x, z, STAIR)[0] < 0.7) | (off(x, z, lane)[0] < 1.7) | (off(x, z, [(p[0], p[2]) for p in SPOT["ladder"]])[0] < 0.95)
    for (a, c), (d, e), _ in BENCH + SEATS: bad |= (x > a - 0.05) & (x < c + 0.05) & (z > d - 0.05) & (z < e + 0.05)
    keep = ~np.isin(G, np.unique(G[bad[F].any(1)])); f, k, g = F[keep], K[keep], G[keep]; print("small stones", len(np.unique(G)), "left", len(np.unique(g)))
    open(path, "wb").write(b"VMSH" + np.array([len(P), len(f)], "<u4").tobytes() + P.tobytes() + f.tobytes() + k.tobytes() + g.tobytes())
def main():
    now, new, land, out, h = sys.argv[1:6]; ground(now, new)
    with open(out + ".txt", "w") as f:
        for b in json.load(open(land + "/rock.json"))["beds"]: f.write(f"pack {b['base']} {b['thick']} {b['hard']}\n")
        f.write(f"frame {BOX[0]} {BOX[1]} {BOX[2]} {BOX[3]}\nroad cut 1.35 {len(CUT)} " + " ".join(f"{x} {y - 0.1} {z}" for x, z, y in CUT) + "\n")
    tool = os.path.join(os.path.dirname(out), "crag-tool-rib"); code = [HERE + "/" + n for n in ("crag.cpp", "crag.hpp", "crag_cross.hpp", "crag_work.hpp", "mesh.hpp")]
    if not os.path.exists(tool) or os.path.getmtime(tool) < max(map(os.path.getmtime, code)): subprocess.run(["g++", "-std=c++20", "-O3", "-march=native", "-w", "-fno-math-errno", "-fno-trapping-math", "-pthread", "-I" + HERE, HERE + "/crag.cpp", "-o", tool], check=True)
    subprocess.run([tool, new, land, out + ".txt", out + "-raw", *map(str, BOX), h, "1.6", "0.8"], check=True, env={**os.environ, "CRAG_BODY": new, "FORM_THREADS": os.environ.get("FORM_THREADS", "4")})
    for e in ("-cut.vmsh", "-chips.vmsh", "-keep.u8", "-rim.f32"): os.replace(out + "-raw" + e, out + e)
    open(out + "-work.txt", "w").close(); carve(out + "-raw.vmsh", out + ".vmsh", new); sweep(out + "-chips.vmsh")
if __name__ == "__main__": main()
