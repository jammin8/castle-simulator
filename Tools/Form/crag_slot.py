import json, os, sys
import numpy as np, manifold3d as m
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_rib as R, crag_ways as W
FOOT, HEAD = np.array([64.6, -58.5]), np.array([59.4, -59.9])
def turned(P):
    u = (FOOT - HEAD) / np.hypot(*(FOOT - HEAD)); n = np.array([-u[1], u[0]]); q = P[:, [0, 2]] - HEAD; return np.c_[q @ n, q @ u, P[:, 1]], u, n
def front(P, F, ys, offs):
    Q, u, n = turned(P); k = np.abs(Q[:, 0]) < 4; T = F[k[F].any(1)]; rays = W.Rays(Q, T, np.array([[-1.5, 0, ys[0] - 1], [1.5, 0, ys[-1] + 1]]), 1); out = []
    for y in ys:
        row = []
        for o in offs: h = rays.hits(o, y); h = h[h < 12]; row.append(h[-1] if len(h) else np.nan)
        out.append(row)
    return np.array(out), u, n
def main():
    src, now, dst, note = sys.argv[1:5]; P, F, K = W.read(src); s, kinds = R.solid(m, P, F, K); road = np.array([[HEAD[0], 15.0, HEAD[1]], [FOOT[0], 8.0, FOOT[1]]]); rays = W.Rays(P, F, road); u = (FOOT - HEAD) / np.hypot(*(FOOT - HEAD)); foot = np.nanmedian([rays.floor(*(HEAD + u * t)[[0]], 8, (HEAD + u * t)[1]) for t in (4.6, 5.0, 5.4)]); head = rays.floor(HEAD[0], 16, HEAD[1]); print("foot", round(float(foot), 2), "ledge", round(float(head), 2))
    ys = np.arange(foot + 0.2, head + 0.1, 0.2); f, u, n = front(P, F, ys, np.linspace(-0.45, 0.45, 7)); face = np.nanmedian(f, 1); face = np.where(np.isnan(face), 0.0, face); print("face", [(round(float(y), 1), round(float(v), 2)) for y, v in zip(ys[::3], face[::3])])
    rng = np.random.default_rng(3); line = [(float((HEAD + u * (face[0] + 0.5))[0]), float(foot), float((HEAD + u * (face[0] + 0.5))[1]))]; cut = []; y = foot + 0.05; back = face[0] - 0.55
    while y < head - 0.05:
        t = min(rng.uniform(0.38, 0.62), head - y + 0.02); k = (ys >= y - 0.1) & (ys < y + t + 0.1); here = float(np.median(face[k])) if k.any() else 0.0; new = min(back - rng.uniform(0.0, 0.22), here - rng.uniform(0.80, 1.05)); new = max(new, back - 1.6, -0.35); back = min(back, new); far = float(np.nanmax(f[k])) + 0.6 if k.any() and np.isfinite(f[k]).any() else 2.5; j = rng.uniform(-0.05, 0.05, 2)
        c = [(back, -0.36 + j[0]), (back, 0.36 + j[1]), (max(far, back + 1.2), 0.48 + j[1]), (max(far, back + 1.2), -0.48 + j[0])]; top_ = max(y + t + 0.25, y + 1.95 if y + t >= head - 0.1 else 0); cut.append(m.Manifold.hull_points(np.array([(*(HEAD + u * a + n * b)[[0]], v, (HEAD + u * a + n * b)[1]) for a, b in c for v in (y, top_)], np.float32))); p = HEAD + u * (back + 0.42); line.append((float(p[0]), float(y), float(p[1]))); y += t
    line.append((float(HEAD[0]), float(head), float(HEAD[1]))); air = m.Manifold.batch_boolean(cut, m.OpType.Add).as_original(); R.save(m, s - air, {**kinds, air.original_id(): 0}, dst, False)
    P, F, _ = W.read(dst); body = m.Manifold.batch_boolean([m.Manifold.cube([0.44, 0.5, 0.40], True).rotate([0, -float(np.degrees(np.arctan2(u[1], u[0]))), 0]).translate([p[0], p[1] + 0.32, p[2]]) for p in line[1:-1]], m.OpType.Add); s2 = m.Manifold(m.Mesh64(P, F.astype("u8"))); print("climber's body in rock", round((s2 ^ body).volume(), 3), "m3 of", round(body.volume(), 2)); gap = [float((s2.min_gap(m.Manifold.sphere(0.02).translate(list(p)), 1.0))) for p in line]; print("line to rock, most", round(max(gap), 2), "m; highest step", round(max(b[1] - a[1] for a, b in zip(line, line[1:])), 2))
    json.dump(dict(name="Thieves' Chimney", points=[[round(v, 3) for v in p] for p in line], width=0.75), open(note, "w"))
if __name__ == "__main__": main()
