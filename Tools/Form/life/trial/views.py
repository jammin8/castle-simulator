import math
import numpy as np


def write(y, path, count=10):
    rows = []
    for name, x, z, dz, far in (("top-west", -34, -26, 8, 44), ("top-mid", 2, -26, 8, 44), ("top-east", 36, -26, 8, 44), ("top-terrace-west", -36, -62, 8, 44), ("top-terrace-east", 40, -64, 8, 44), ("top-north", 0, -92, 6, 50)):
        h = y.level(x, z)
        rows.append(f"{name} fly {x} {h + far:.1f} {z + dz} {x} {h:.1f} {z} 52")
    things = np.array([q.o for q in y.puts if q is not None and q.y1 - q.y0 > 0.3])
    pick, bare = [], []
    for name, wide, line in y.trails:
        for k in range(6, len(line) - 24, 7):
            a, b = line[k], line[k + 12]
            for e in (1, -1):
                p, d = (a, b - a) if e > 0 else (b, a - b)
                long = np.hypot(*d)
                if long < 1.5:
                    continue
                d = d / long
                h = y.level(*p)
                q = things[:, [0, 2]] - p
                s, t = q @ d, q @ np.array([-d[1], d[0]])
                seen = (s > 1.0) & (s < 16) & (np.abs(t) < 0.62 * s) & (np.abs(things[:, 1] - h) < 3)
                open_ = min((w[0] for w in (y.wall(p[0], h + 1.6, p[1], *(d * math.cos(c) + np.array([-d[1], d[0]]) * math.sin(c)), 18.0) for c in (-0.3, 0.0, 0.3)) if w is not None), default=18.0)
                pick.append((min(open_, 12) * 0.12 + min(30, seen.sum()) * 0.05, p, d, h))
                if open_ > 6:
                    bare.append((seen.sum() - 0.4 * open_, p, d, h))
    pick.sort(key=lambda q: -q[0])
    done = []
    for score, p, d, h in pick:
        if len(done) >= count:
            break
        if any(np.hypot(*(p - q)) < 13 for q, _ in done):
            continue
        done.append((p, d))
        t = p + d * 9
        rows.append(f"eye-{len(done)} stand {p[0]:.2f} {h:.2f} {p[1]:.2f} {t[0]:.2f} {y.level(*t) + 1.0:.2f} {t[1]:.2f} 62")
    bare.sort(key=lambda q: q[0])
    empty = []
    for score, p, d, h in bare:
        if len(empty) >= 4:
            break
        if any(np.hypot(*(p - q)) < 16 for q in empty):
            continue
        empty.append(p)
        t = p + d * 9
        rows.append(f"bare-{len(empty)} stand {p[0]:.2f} {h:.2f} {p[1]:.2f} {t[0]:.2f} {y.level(*t) + 1.0:.2f} {t[1]:.2f} 62")
    open(path, "w").write("\n".join(rows) + "\n")
