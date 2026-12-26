import os, sys
import numpy as np, manifold3d as m
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import crag_one as O, crag_scarp as S, crag_ways as W
BOXES = {"foot": (54.8, 71.0, -31.0, -20.0)}
SIDES = {"nwest": "west north", "ncorner": "north", "neast": "north", "prom": "east", "eagle": "east", "water": "east", "pass": "north", "foot": "east"}


def main():
    now, src, dst, rockdir = sys.argv[1:5]; H = np.fromfile(now + "/top.f32", "<f4").reshape(2305, 2049).astype(float); g = .25; load = {}; ways = []
    for l in open(os.environ.get("ROADS", "Build/Form/try/crag.txt")):
        if l.startswith("road "): q = np.array(l.split()[4:], float).reshape(-1, 3); ways.append(np.concatenate([a + (b - a) * np.linspace(0, 1, 9)[:, None] for a, b in zip(q, q[1:])]) if len(q) > 1 else q)
    ways = np.concatenate(ways); keep = {}
    for nm, sides in SIDES.items():
        if nm in BOXES: a, b, c, d = BOXES[nm]; X, Z = np.meshgrid(np.arange(a, b + .01, g), np.arange(c, d + .01, g), indexing="ij"); wx, wz = X, Z; border = np.minimum.reduce([X - a, b - X, Z - c, d - Z]); R3, o3 = np.eye(3), np.zeros(3)
        else:
            pl = S.PLACES[nm]; R3, o3 = O.frame_of(dict(pl, up=0)); x0, x1 = pl["span"]; l = (np.array([(p, 0, q) for p, q, y in pl["line"]], float) - o3) @ R3.T; l = l[np.argsort(l[:, 0])]; X, Z = np.meshgrid(np.arange(x0 - 1, x1 + 1.01, g), np.arange(-6, 22.01, g), indexing="ij"); q = np.stack([X, X * 0, Z], -1) @ R3 + o3; wx, wz = q[..., 0], q[..., 2]; edge = np.interp(X[:, 0], l[:, 0], l[:, 2])[:, None]; border = np.minimum.reduce([X - x0 + 1, x1 + 1 - X, edge + 14 - Z]); border = np.where(Z < edge + .3, -9, border)
        land = nd.map_coordinates(H, [(wz + 312) * 4, (wx + 256) * 4], order=1); near = ways[(ways[:, 0] > wx.min() - 4) & (ways[:, 0] < wx.max() + 4) & (ways[:, 2] > wz.min() - 4) & (ways[:, 2] < wz.max() + 4)]; F = nd.maximum_filter(land, 5) + .4 - (.9 if nm not in BOXES else 1.6) * np.maximum(0, (4 if nm not in BOXES else 2) - border)
        if len(near): D = np.stack([np.hypot(wx - p[0], wz - p[2]) for p in near], -1); lv = near[D.argmin(-1), 1]; D = D.min(-1); F = np.minimum(F, np.where(D < 6, lv - .02 + np.maximum(0, D - 1.3) * 1.3, 99))
        F = np.where(border < 0, -60, F); prisms = O.block((X.min(), -80, Z.min()), (X.max(), 80, Z.max())) - O.field(X, Z, F, 90.0); T = np.c_[R3.T, o3].astype(np.float32); prisms = prisms.transform(T)
        for s in sides.split():
            if s not in load: P, C, K = W.read(f"{src}/crag-{s}-cut.vmsh"); load[s] = m.Manifold(m.Mesh64(P, C.astype("u8"))); keep[s] = np.fromfile(f"{src}/crag-{s}-keep.u8", "u1").reshape(1153, 1025)
            v = load[s].volume(); load[s] = (load[s] - prisms).simplify(.002); print(nm, s, load[s].status(), "filled", round(v - load[s].volume(), 1)); Pr, Fr, _ = W.read(f"{rockdir}/crag-{s}.vmsh"); c = Pr[Fr].mean(1); k = (c[:, 0] > wx.min()) & (c[:, 0] < wx.max()) & (c[:, 2] > wz.min()) & (c[:, 2] < wz.max()); top = np.full(H.shape, -99.0); q = Pr[Fr[k]]; u = np.array([(a, b) for a in np.linspace(0, 1, 7) for b in np.linspace(0, 1, 7) if a + b <= 1.001])
            for a, b in u: p = q[:, 0] + (q[:, 1] - q[:, 0]) * a + (q[:, 2] - q[:, 0]) * b; np.maximum.at(top, (((p[:, 2] + 312) * 4).round().astype(int), ((p[:, 0] + 256) * 4).round().astype(int)), p[:, 1])
            t = top[((wz + 312) * 4).round().astype(int), ((wx + 256) * 4).round().astype(int)]; over = (border > .5) & (F > t + .2) & (F > land - .6); jj, ii = ((wx[over] + 256) * 2).round().astype(int), ((wz[over] + 312) * 2).round().astype(int); keep[s][ii, jj] = np.maximum(keep[s][ii, jj], 140)
    os.makedirs(dst, exist_ok=True)
    for s, cut in load.items():
        parts = [p for p in cut.decompose() if p.volume() > .05]; cut = m.Manifold.batch_boolean(parts, m.OpType.Add); q = cut.to_mesh64(); v = np.asarray(q.vert_properties)[:, :3]; t = np.asarray(q.tri_verts).astype("<i4"); open(f"{dst}/crag-{s}-cut.vmsh", "wb").write(b"VMSH" + np.array([len(v), len(t)], "<u4").tobytes() + v.astype("<f8").tobytes() + t.tobytes() + np.zeros(len(t), "u1").tobytes() + np.zeros(len(t), "<i4").tobytes()); keep[s].tofile(f"{dst}/crag-{s}-keep.u8"); print(s, len(t), round(cut.volume(), 1))


if __name__ == "__main__": main()
