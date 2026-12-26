import json, os, sys
import numpy as np

def outer(path):
    out, name = {}, None
    for line in open(path):
        q = line.split()
        if len(q) == 1: name = q[0]; out[name] = []
        elif name and len(q) == 5: out[name].append([float(v) for v in q])
    return {k: np.array(v) for k, v in out.items()}

def join(water, more):
    for name, far in more.items():
        points = [q for q in water["streams"][name]["points"] if not q.get("outer")]; here = np.array([(q["x"], q["z"]) for q in points]); gap = np.hypot(*(here - far[0, :2]).T); k = int(gap.argmin()); near = points[:k + 1]; far = far[1:] if gap[k] < 1 else far; last = near[-1]; top = min(last["surface"], points[k]["surface"])
        rise = float(np.max(np.diff(np.r_[top, far[:, 2]]))); top = np.minimum.accumulate(np.r_[top, far[:, 2]])[1:]
        added = [dict(x=round(float(x), 2), z=round(float(z), 2), surface=round(float(t), 3), bed=round(float(min(b, t - 0.05)), 3), left=round(float(w), 3), right=round(float(w), 3), flow=last["flow"], outer=True) for (x, z, _, b, w), t in zip(far, top)]
        water["streams"][name]["points"] = near + added; print("%s: %d points kept, %d taken away, %d added, joint at (%.1f, %.1f), gap %.2f m, surface step %.3f m, highest rise taken out %.3f m, ends at (%.0f, %.0f) y %.1f" % (name, k + 1, len(points) - k - 1, len(added), last["x"], last["z"], gap[k], added[0]["surface"] - last["surface"], max(rise, 0), added[-1]["x"], added[-1]["z"], added[-1]["surface"]))
    return water

if __name__ == "__main__":
    source, streams, out = sys.argv[1:4]; water = join(json.load(open(source)), outer(streams)); json.dump(water, open(out + ".new", "w")); os.replace(out + ".new", out)
