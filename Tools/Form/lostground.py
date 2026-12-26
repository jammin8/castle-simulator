import sys
import numpy as np
from scipy import ndimage as nd
sys.path.insert(0, __file__.rsplit("/", 1)[0])
import plan

SHAPE, X0, Z0, S = (1153, 1025), -256.0, -312.0, 0.5

def read(name): return np.fromfile(name, "<f4").reshape(SHAPE).astype(float)

def near(lines, reach):
    mark = np.zeros(SHAPE, bool)
    for line in lines:
        q = np.asarray(line, float)
        for a, b in zip(q, q[1:]) if len(q) > 1 else ((q[0], q[0]),):
            for s in np.linspace(0, 1, int(np.hypot(*(b - a)) / 0.25) + 2):
                x, z = a + (b - a) * s; i, j = int(round((z - Z0) / S)), int(round((x - X0) / S))
                if 0 <= i < SHAPE[0] and 0 <= j < SHAPE[1]: mark[i, j] = True
    return nd.distance_transform_edt(~mark) * S <= reach

def places(mask, value, least):
    part, n = nd.label(nd.binary_dilation(mask, iterations=2)); rows = []
    for k, box in enumerate(nd.find_objects(part), 1):
        here = (part[box] == k) & mask[box]; size = here.sum() * S * S
        if size < least: continue
        v = np.where(here, np.abs(value[box]), 0); i, j = np.unravel_index(v.argmax(), v.shape)
        rows.append((float(v.max()), float(size), (box[1].start + j) * S + X0, (box[0].start + i) * S + Z0))
    return sorted(rows, reverse=True)

def named(name):
    out = {}
    for l in open(name):
        q = l.split()
        if q[0] in ("road", "trod"): v = [float(t) for t in q[3:]]; out.setdefault(q[1], []).append((float(q[2]), list(zip(v[::2], v[1::2]))))
    return out

def main(planned, roads, trods, built):
    p = read(planned); m = read(built); m = np.where(np.isfinite(m) & (m > -1e6), m, p); off = m - np.clip(m, nd.minimum_filter(p, 5), nd.maximum_filter(p, 5))
    ring = [tuple(q[:2]) for q in plan.ring()]; lines = {**named(roads), **named(trods)}
    kinds = {}
    for n, items in lines.items():
        for wide, line in items: kinds.setdefault("road" if wide >= 2.4 else "footpath", []).append((n, near([line], wide / 2 + 3)))
    kinds["gate"] = [(str(g["name"]), near([[tuple(g["at"][:2])]], g["width"] / 2 + 3)) for g in plan.GATES.values()]
    kinds["wall foot"] = [("ring", near([ring + ring[:1]], 5.5))]
    inside = near([ring + ring[:1]], 2.5)
    deep = np.abs(off) > 1; print(f"outside the plan's heights within 1 m, by more than 1 m: {deep.sum() * S * S:.0f} m2; more than 3 m: {(np.abs(off) > 3).sum() * S * S:.0f} m2; more than 6 m: {(np.abs(off) > 6).sum() * S * S:.0f} m2")
    for r in places(np.abs(off) > 3, off, 2)[:20]: print(f"  over 3 m: {r[0]:.1f} m, {r[1]:.0f} m2, near ({r[2]:.0f}, {r[3]:.0f})")
    a, b = max_step(p), max_step(m); new = (b > 2) & (nd.maximum_filter(a, 5) <= 1.2)
    print(f"steps over 2 m in half a metre: plan {(a > 2).sum()}, built {(b > 2).sum()}, built where the plan has none over 1.2 m: {new.sum()}")
    for r in places(new, b, 0)[:12]: print(f"  new step {r[0]:.1f} m near ({r[2]:.0f}, {r[3]:.0f})")
    bad = 0
    for kind, items in kinds.items():
        for n, zone in items:
            for r in places(deep & zone & ~(inside if kind != "wall foot" else np.zeros(SHAPE, bool)), off, 0.5): bad += 1; print(f"  FAULT {kind} {n}: {r[0]:.1f} m off the plan, {r[1]:.1f} m2, near ({r[2]:.1f}, {r[3]:.1f})")
    print("PASS" if not bad else f"{bad} places within 3 m of a road, footpath, gate or wall foot")

def max_step(h):
    out = np.zeros_like(h); d = np.abs(np.diff(h, axis=0)); out[:-1] = np.maximum(out[:-1], d); out[1:] = np.maximum(out[1:], d)
    d = np.abs(np.diff(h, axis=1)); out[:, :-1] = np.maximum(out[:, :-1], d); out[:, 1:] = np.maximum(out[:, 1:], d); return out

if __name__ == "__main__": main(*sys.argv[1:5])
