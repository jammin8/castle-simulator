import json, os, subprocess, sys
import numpy as np
from scipy import ndimage as nd
BANDS = ((0, 8), (8, 15), (15, 25), (25, 40)); STEPS = (0.5, 1, 2, 4, 8, 32); REF = os.path.expanduser("~/.t3/scratch/vesper-land/ref"); BASE = os.path.expanduser("~/.t3/scratch/vesper-form")

def table(h, mask=None):
    ok = np.isfinite(h) if mask is None else np.isfinite(h) & mask; full = np.where(np.isfinite(h), h, np.nanmedian(h)); soft = nd.gaussian_filter(full, 3); gz, gx = np.gradient(soft, 0.5); slope = np.degrees(np.arctan(np.hypot(gx, gz))); known = np.isfinite(h); out = {}
    for d in STEPS:
        s = int(d / 0.5); r = np.full(h.shape, np.nan); a = full[s:-s, s:-s]; r[s:-s, s:-s] = np.maximum(np.abs(full[2 * s:, s:-s] + full[:-2 * s, s:-s] - 2 * a), np.abs(full[s:-s, 2 * s:] + full[s:-s, :-2 * s] - 2 * a)) / 2
        near = np.zeros(h.shape, bool); near[s:-s, s:-s] = known[2 * s:, s:-s] & known[:-2 * s, s:-s] & known[s:-s, 2 * s:] & known[s:-s, :-2 * s]
        for b, (lo, hi) in enumerate(BANDS): v = r[ok & near & (slope >= lo) & (slope < hi)]; out[d, b] = (np.median(v), (v < 0.05).mean(), len(v)) if len(v) > 400 else (np.nan, np.nan, len(v))
    return out

def real():
    keep = f"{BASE}/out/real-ground.json"
    if not os.path.exists(keep):
        from PIL import Image
        Image.MAX_IMAGE_PIXELS = None; rows = [table(np.array(Image.open(f"{REF}/{f}")).astype(float)) for f in sorted(os.listdir(REF)) if f.endswith(".tif")]; json.dump([[f"{d} {b}", *[[float(q[d, b][k]) for q in rows] for k in (0, 1)]] for d in STEPS for b in range(len(BANDS))], open(keep, "w"))
    return {(float(k.split()[0]), int(k.split()[1])): (a, b) for k, a, b in json.load(open(keep))}

def main(mesh, now, out):
    raw = f"{out}/drape.bin"; subprocess.run([f"{BASE}/out/drape", mesh, raw], check=True); b = np.fromfile(raw, "u1"); n = 2305 * 2049; h = np.frombuffer(b[:4 * n].tobytes(), "<f4").reshape(2305, 2049).astype(float); kind = b[4 * n:].reshape(2305, 2049); os.remove(raw)
    built = (kind >= 18) | ~np.isfinite(h); h = (h[:-1:2, :-1:2] + h[1::2, :-1:2] + h[:-1:2, 1::2] + h[1::2, 1::2]) / 4; built = built[:-1:2, :-1:2] | built[1::2, :-1:2] | built[:-1:2, 1::2] | built[1::2, 1::2]; kind = kind[:-1:2, :-1:2]; h[built] = np.nan
    z, x = np.mgrid[:h.shape[0], :h.shape[1]] * 0.5; x -= 255.875; z -= 311.875; ring = np.loadtxt(f"{now}/ring.txt"); far = np.full(h.shape, 1e9); inside = np.zeros(h.shape, bool)
    for (ax, az), (bx, bz) in zip(ring, np.roll(ring, -1, 0)): t = np.clip(((x - ax) * (bx - ax) + (z - az) * (bz - az)) / max(1e-9, (bx - ax) ** 2 + (bz - az) ** 2), 0, 1); far = np.minimum(far, np.hypot(x - ax - t * (bx - ax), z - az - t * (bz - az))); inside ^= ((az > z) != (bz > z)) & (x < (bx - ax) * (z - az) / ((bz - az) or 1e-9) + ax)
    deep = np.fromfile(f"{now}/inner-depth.u8", "u1").reshape(1153, 1025)[:h.shape[0], :h.shape[1]] / 20.0; dry = ~np.isin(kind, [0, 13, 14, 15, 17]) & (deep > 0.5); zones = (("3 to 40 m from the walls", ~inside & (far > 3) & (far < 40) & dry), ("40 to 110 m", ~inside & (far >= 40) & (far < 110) & dry), ("over 110 m", ~inside & (far >= 110) & dry)); ref = real(); lines = ["# The soil beside real ground", "", "Only ground with more than half a metre of soil; rock is judged beside the rock scans. Relief: how far a point lies off the straight line between its neighbours at that distance, middle value in metres. Real: three alpine survey tiles, the least and the most of them. A mark stands where ours is over 1.5 times the most (rough) or under the least divided by 1.5 (smooth).", ""]; bad = 0; total = 0
    for name, m in zones:
        q = table(h, m); lines += [f"## {name}", "| Slope | " + " | ".join(f"{d:g} m" for d in STEPS) + " | quieter than 5 cm at 1 m |", "|---|" + "---|" * (len(STEPS) + 1)]
        for b, (lo, hi) in enumerate(BANDS):
            row = []
            for d in STEPS:
                v, r = q[d, b][0], np.array(ref[float(d), b][0]); r = r[np.isfinite(r)]
                if not np.isfinite(v) or not len(r): row.append("-"); continue
                w = "rough" if v > 1.5 * r.max() else "smooth" if v < r.min() / 1.5 else ""; bad += bool(w); total += 1; row.append(f"{v:.3f} ({r.min():.3f} to {r.max():.3f}) {'**' + w + '**' if w else ''}".strip())
            v, r = q[1, b][1], np.array(ref[1.0, b][1]); r = r[np.isfinite(r)]; row.append(f"{100 * v:.0f} % ({100 * r.min():.0f} to {100 * r.max():.0f})" if np.isfinite(v) and len(r) else "-"); lines.append(f"| {lo} to {hi}° | " + " | ".join(row) + " |")
        lines.append("")
    lines.insert(3, f"**{total - bad} of {total} values are inside the real range.**\n"); open(f"{out}/ground.md", "w").write("\n".join(lines) + "\n"); print("\n".join(lines))

if __name__ == "__main__": main(*sys.argv[1:4])
