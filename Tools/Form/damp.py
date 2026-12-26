import json, os, sys
import numpy as np
from scipy import ndimage as nd
base = sys.argv[1] if len(sys.argv) > 1 else os.environ.get("FORM_BASE", ".")
shape = (1153, 1025); z, x = np.mgrid[:1153, :1025] * 0.5; x -= 256; z -= 312
load = lambda name, kind: np.fromfile(f"{base}/{name}", kind).reshape(shape)

def main():
    stamp = os.path.getmtime(f"{base}/now/inner-damp.u8") if os.path.exists(f"{base}/now/inner-damp.u8") else 0
    ground = load("now/inner.f32", "<f4").astype(float); rock = load("now/inner-depth.u8", "u1") / 20.0; flow = load("land/inner-flow.u8", "u1") / 255.0; water = json.load(open(f"{base}/water.json"))
    level = np.full(shape, np.nan)
    for s in water["streams"].values():
        q = np.array([(p["x"], p["z"], p["surface"], max(p["left"], p["right"])) for p in s["points"]], float); d = np.r_[0, np.cumsum(np.hypot(*np.diff(q[:, :2], axis=0).T))]; t = np.arange(0, d[-1], 0.25); a = np.stack([np.interp(t, d, q[:, k]) for k in range(4)], 1)
        i, j = np.round((a[:, 1] + 312) * 2).astype(int), np.round((a[:, 0] + 256) * 2).astype(int); ok = (i >= 0) & (j >= 0) & (i < 1153) & (j < 1025); level[i[ok], j[ok]] = np.fmin(level[i[ok], j[ok]], a[ok, 2])
    for s in water["still"]:
        o = np.array(s["outline"], float); m = np.zeros(shape, bool); i0, i1 = np.clip(((o[:, 1].min() + 312) * 2, (o[:, 1].max() + 312) * 2 + 2), 0, 1152).astype(int); j0, j1 = np.clip(((o[:, 0].min() + 256) * 2, (o[:, 0].max() + 256) * 2 + 2), 0, 1024).astype(int); X, Z = x[i0:i1, j0:j1], z[i0:i1, j0:j1]; c = np.zeros(X.shape, bool)
        for (ax, az), (bx, bz) in zip(o, np.roll(o, -1, 0)): c ^= ((az > Z) != (bz > Z)) & (X < (bx - ax) * (Z - az) / ((bz - az) or 1e-9) + ax)
        m[i0:i1, j0:j1] = c; level[m] = s["level"]
    far, (i, j) = nd.distance_transform_edt(np.isnan(level), return_indices=True); far *= 0.5; near = nd.gaussian_filter(level[i, j], 6); near = np.where(far < 2, level[i, j], near); soft = nd.gaussian_filter(ground, 10); rise = np.maximum(soft - near, 0)
    table = near + rise * (1 - np.exp(-far / 28)) * 0.72; depth = np.clip(ground - table, 0, 12.75)
    gz, gx = np.gradient(nd.gaussian_filter(ground, 3), 0.5); slope = np.hypot(gx, gz); wide = nd.gaussian_filter(ground, 14) - nd.gaussian_filter(ground, 3); gather = np.clip(flow * 1.6 + 0.7 * np.clip(wide, -0.4, 0.8) - 2.2 * np.maximum(slope - 0.06, 0), 0, 1)
    perched = np.where(rock > 0.1, np.clip(rock * (1.15 - gather), 0.05, None), 12.75); depth = np.where(gather > 0.25, np.minimum(depth, perched), depth)
    kind = load("now/inner-kind.u8", "u1"); wet = np.isin(kind, [11, 12]); depth = np.where(wet, 0, depth); depth = np.where(rock <= 0.1, np.maximum(depth, 0.4), depth); depth = nd.gaussian_filter(depth, 1.0)
    import brook; depth = brook.damp(depth, base)
    (depth * 20).round().clip(0, 255).astype("u1").tofile(f"{base}/now/inner-damp.u8"); m = 1 - np.clip((depth - 0.10) / 0.70, 0, 1); m = m * m * (3 - 2 * m) * np.clip(1.4 - 4 * slope, 0, 1); now = lambda n: f"{base}/now/{n}"; age = lambda n: os.path.getmtime(now(n)) if os.path.exists(now(n)) else 0
    if age("mask-wet.u8") > stamp: os.replace(now("mask-wet.u8"), now("mask-wet-ground.u8"))
    if age("mask-wet-ground.u8"): m = np.maximum(m, load("now/mask-wet-ground.u8", "u1") / 255.0); print("wet places drawn by the ground's owner are kept")
    (m * 255).round().astype("u1").tofile(f"{base}/now/mask-wet.u8")
    print(f"depth to water: middle {np.median(depth):.2f} m, under 0.3 m {100 * (depth < 0.3).mean():.1f} %, under 1 m {100 * (depth < 1).mean():.1f} %; wet ground {100 * (m > 0.5).mean():.1f} %")
    for name, a, b in (("Crown road", 6, 30), ("middle field", 0, 80), ("ditch floor", 1.6, 11.8), ("lower ward", 0, -25), ("Terrace", 0, -70), ("mine place", 16, 13), ("farm", 80, 45), ("river side", 100, 60)): print("  %-13s %.2f m to water, %.2f m to rock" % (name, depth[int((b + 312) * 2), int((a + 256) * 2)], rock[int((b + 312) * 2), int((a + 256) * 2)]))
    try:
        from PIL import Image
        l = np.clip(0.5 + (ground - nd.shift(ground, (1, 1), order=0)) * 1.2, 0, 1); c = np.stack([l * (1 - 0.8 * m), l * (1 - 0.3 * m), l * (1 - 0.0 * m) + 0.25 * m], 2).clip(0, 1); Image.fromarray((c * 255).astype("u1")).save(f"{base}/now/mask-wet.png")
    except ImportError: pass

main()
