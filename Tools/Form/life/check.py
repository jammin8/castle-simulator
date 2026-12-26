import collections, json, math, os, sys, time
import numpy as np
from manifold3d import Manifold, Mesh64
from scipy import ndimage
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import yard, tidy
from bake import turned


def main():
    world, copies = sys.argv[1], sys.argv[2]
    t0 = time.time()
    y = yard.Yard(world)
    rows = [q for q in json.load(open(copies)) if q.get("part") == "life"]
    things = []
    for row in rows:
        p, f = np.asarray(row["points"], float), np.asarray(row["faces"], np.int64)
        for frame in row["frames"]:
            M, o = turned(frame)
            things.append((row["name"].split("/")[1], row["name"].split("/")[2], frame, p @ M.T + o, f))
    print(f"{len(things)} copies of {len(rows)} shapes, {sum(len(q[4]) for q in things)} triangles")
    bad = collections.defaultdict(list)
    solids, near = [], collections.defaultdict(list)
    for k, (name, v, fr, p, f) in enumerate(things):
        solids.append(Manifold(Mesh64(p, f.astype(np.uint64))))
        a, b = p.min(0), p.max(0)
        for i in range(math.floor(a[0] / 3), math.floor(b[0] / 3) + 1):
            for j in range(math.floor(a[2] / 3), math.floor(b[2] / 3) + 1):
                near[i, j].append(k)
    whole = y.whole
    for k, (name, v, fr, p, f) in enumerate(things):
        why, gap = (None, 0.0) if name in yard.HUNG else tidy.stand(whole, solids, near, k, p)
        if why:
            bad[why].append((name, v, *np.round(fr[:3], 1), round(gap, 3)))
    seen = set()
    for cell in near.values():
        for i, a in enumerate(cell):
            for b in cell[i + 1:]:
                if (a, b) in seen:
                    continue
                seen.add((a, b))
                pa, pb = things[a][3], things[b][3]
                if np.any(pa.min(0) > pb.max(0)) or np.any(pb.min(0) > pa.max(0)):
                    continue
                q = solids[a] ^ solids[b]
                if not q.is_empty() and q.volume() > 8e-4:
                    bad["through each other"].append((things[a][0], things[b][0], *np.round(things[a][2][:3], 1), round(q.volume() * 1000, 1)))
    def blocked(at, r=0.27, y0=0.35, y1=1.65):
        for m in near.get((math.floor(at[0] / 3), math.floor(at[2] / 3)), ()):
            p = things[m][3]
            if p[:, 1].max() < at[1] + y0 or p[:, 1].min() > at[1] + y1 or np.any(p[:, [0, 2]].min(0) > at[[0, 2]] + r) or np.any(p[:, [0, 2]].max(0) < at[[0, 2]] - r):
                continue
            q = Manifold.cylinder(y1 - y0, r, r, 10).rotate((-90, 0, 0)).translate((at[0], at[1] + y0, at[2]))
            both = q ^ solids[m]
            if not both.is_empty() and both.volume() > 1e-5:
                return things[m][0]
        return None
    for q in y.places:
        if q["what"] in ("door", "stair", "gate") and q["part"] not in ("farm", "places"):
            f = q["face"] / max(1e-9, np.hypot(*q["face"]))
            for e in (-0.6, 0.0, 0.6):
                who = blocked(q["at"] + np.array([f[0] * e, 0, f[1] * e]))
                if who:
                    bad["in a doorway"].append((q["name"], who))
                    break
    for w in y.ways:
        if "drain" in w["name"]:
            continue
        for a, b in zip(w["line"], w["line"][1:]):
            n = max(1, int(np.linalg.norm(b[:3] - a[:3]) / 0.45))
            for i in range(n):
                who = blocked(a[:3] + (b[:3] - a[:3]) * i / n)
                if who:
                    bad["on a way"].append((w["name"], who, *np.round(a[:3], 1)))
                    break
    ways = tidy.Ways(y)
    block = np.zeros(ways.shape[0] * ways.shape[1], bool)
    for name, v, fr, p, f in things:
        block[ways.cells(p, f)] = True
    for who, wide, cart in (("a person", 0.28, False), ("a cart", 1.05, True)):
        free, have, could, lost = ways.look(block.reshape(ways.shape), wide, cart)
        print(f"{who} from the Crown gate reaches {have.sum() * 0.01:.0f} m2; without the things {could.sum() * 0.01:.0f} m2")
        if lost:
            bad[who + " cannot reach"].append(tuple(n for n, _ in lost))
    by = collections.defaultdict(list)
    for name, v, fr, p, f in things:
        by[name, v].append(fr)
    twins = 0
    for key, fs in by.items():
        a = np.array(fs)
        for i in range(len(a)):
            d = np.hypot(a[i + 1:, 0] - a[i, 0], a[i + 1:, 2] - a[i, 2])
            turn = np.abs((a[i + 1:, 3] - a[i, 3] + math.pi) % (2 * math.pi) - math.pi)
            t, z, l = (0.049, 0.0145, 0.029) if key[0] in yard.STOCK else (math.radians(12), 0.06, 0.14)
            same = (d < 15) & (turn < t) & (np.abs(a[i + 1:, 5] / a[i, 5] - 1) < z) & (np.abs(a[i + 1:, 4] - a[i, 4]) < l)
            twins += int(same.sum())
    print("twins within 15 m:", twins)
    free = (y.walk & ~y.taken).sum() * y.STEP ** 2
    print(f"open ground outside the ways {free:.0f} m2")
    outdoors = [q for q in things if abs(q[2][1] - y.level(q[2][0], q[2][2])) < 1.0 and y.walk[y.cell(q[2][0], q[2][2])]]
    mask = np.zeros(y.walk.shape, bool)
    for q in outdoors:
        mask[y.cell(q[2][0], q[2][2])] = True
    gap = ndimage.distance_transform_edt(~mask) * y.STEP
    print(f"outdoors {len(outdoors)} things; distance from open ground to the next thing: middle {np.median(gap[y.walk]):.1f} m, 95% {np.quantile(gap[y.walk], 0.95):.1f} m, most {gap[y.walk].max():.1f} m")
    for why, q in bad.items():
        print(f"BAD {why}: {len(q)}", *q[:14], sep="\n    ")
    print("faults:", sum(len(q) for q in bad.values()), f"{time.time() - t0:.0f} s")


main() if __name__ == "__main__" else None
