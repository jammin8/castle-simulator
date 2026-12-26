import math, os, sys
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import plan
mesh = sys.argv[1]; base = mesh[:-5]; b = np.memmap(mesh, np.uint8, "r"); n, m = (int(v) for v in np.frombuffer(b[4:12], "<u4")); o = 12
p = np.frombuffer(b, "<f8", 3 * n, o).reshape(-1, 3); o += 24 * n; t = np.frombuffer(b, "<i4", 3 * m, o).reshape(-1, 3); o += 12 * m; kind = np.frombuffer(b, "u1", m, o); o += m; tag = np.frombuffer(b, "<u4", m, o); land = np.zeros(256, bool); title = {}
for line in open(base + ".names", errors="replace"):
    q = line.split()
    if q and q[0] == "kind" and q[-1] == "land": land[int(q[1])] = True
    if q and q[0] == "tag": title[int(q[1])] = " ".join(q[2:-1])
first = p[t[:, 0]]; faults = []

class Near:
    def __init__(self, x, z, reach):
        k = np.nonzero((np.abs(first[:, 0] - x) < reach + 1.5) & (np.abs(first[:, 2] - z) < reach + 1.5) & (kind != 255))[0]; v = p[t[k]]; a, c, d = v[:, 0], v[:, 1], v[:, 2]
        area = (c[:, 0] - a[:, 0]) * (d[:, 2] - a[:, 2]) - (c[:, 2] - a[:, 2]) * (d[:, 0] - a[:, 0]); up = area < -1e-7
        self.k, self.a, self.c, self.d, self.area = k[up], a[up], c[up], d[up], area[up]
    def hits(self, x, z):
        a, c, d = self.a, self.c, self.d; u = ((x - a[:, 0]) * (d[:, 2] - a[:, 2]) - (z - a[:, 2]) * (d[:, 0] - a[:, 0])) / self.area; v = ((c[:, 0] - a[:, 0]) * (z - a[:, 2]) - (c[:, 2] - a[:, 2]) * (x - a[:, 0])) / self.area
        i = np.nonzero((u >= -1e-9) & (v >= -1e-9) & (u + v <= 1 + 1e-9))[0]; return sorted(((float(a[j, 1] + u[j] * (c[j, 1] - a[j, 1]) + v[j] * (d[j, 1] - a[j, 1])), int(self.k[j])) for j in i), reverse=True)

print(f"{'building':16s} {'floor':>7s} {'highest ground inside, over the floor':>38s}  at"); boxes = []
for h in plan.BUILDINGS.values():
    (x0, z0), (wide, deep), turn, level = h["at"], h["size"], h["turn"], h["level"]; c, s = math.cos(turn), math.sin(turn); near = Near(x0, z0, math.hypot(wide, deep) / 2); floors, soil = [], []
    for u in np.arange(-wide / 2 + 1.0, wide / 2 - 0.95, 0.25):
        for v in np.arange(-deep / 2 + 1.0, deep / 2 - 0.95, 0.25):
            x, z = x0 + u * c + v * s, z0 - u * s + v * c; q = near.hits(x, z); low = [y for y, _ in q if level - 0.6 < y < level + 0.75]; floors += low[-1:]; soil += [(y, round(x, 1), round(z, 1), title.get(int(tag[k]), "?")) for y, k in q if land[kind[k]] and not title.get(int(tag[k]), "").startswith(("farm/", "place/"))][:1]
    if not floors: print(f"{h['name']:16s} no floor found"); faults.append(h["name"] + ": no floor found"); continue
    floor = float(np.median(floors)); top = max(soil) if soil else None; over = top[0] - floor if top else -9.0; bad = over > 0.15 and h["name"] not in ("Sheepfold",) or over > 0.6
    print(f"{h['name']:16s} {floor:7.2f} {('%.2f m' % over) if top else 'none':>38s}  {top[1:] if top else ''}{'  FAIL' if bad else ''}")
    if bad: faults.append(f"{h['name']}: ground {over:.2f} m over the floor inside, at {top[1:3]}")

print(f"\n{'door':44s} {'sill':>7s} {'step down, at 0.4 / 0.8 / 1.3 m in front':>42s}  lowest cover")
for line in open(base + ".places", errors="replace"):
    q = line.split()
    if len(q) < 10 or q[0] != "door" or q[-1] != "farm": continue
    x, y, z, fx, fz, wide, tall = (float(v) for v in q[2:9]); near = Near(x, z, 2.5); steps, heads = [], []
    for out in (0.4, 0.8, 1.3):
        rows = []
        for a in (-0.25, 0.0, 0.25):
            c = near.hits(x + fx * out - fz * a, z + fz * out + fx * a); under = [v for v, _ in c if v < y + 0.9]; above = [v for v, _ in c if v >= y + 0.9]; rows.append(under[0] if under else -99.0); heads += [v - y for v in above if v < y + 1.6 and not (out > 1 and v < y + 1.15)]
        steps.append(y - float(np.median(rows)))
    upper = min(steps) > 1.4; bad = not upper and (max(abs(steps[0]), abs(steps[1] - steps[0]), abs(steps[2] - steps[1])) > 0.45 or heads)
    print(f"{q[1]:44s} {y:7.2f} {' / '.join('%.2f' % v for v in steps):>42s}  {'%.2f' % min(heads) if heads else '-'}{'  upper door' if upper else ''}{'  FAIL' if bad else ''}")
    if bad: faults.append(f"{q[1]} at ({x:.1f}, {z:.1f}): steps {', '.join('%.2f' % v for v in steps)}" + (f", something {min(heads):.2f} m over the sill in front" if heads else ""))
print(f"\n{len(faults)} faults"); [print("  ", f) for f in faults]
