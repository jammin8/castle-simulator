import json, os, sys
import numpy as np
from scipy import ndimage as nd
from scipy.special import ndtr
import rough

def middle(h, seed=77):
    rough.STEP, rough.X0, rough.Z0, rough.H, rough.W = 2.0, -1024.0, -1024.0, 1025, 1025; r = np.random.default_rng(seed); q = json.load(open(os.path.join(os.path.dirname(os.path.abspath(rough.__file__)), "rough.json")))
    z, x = np.mgrid[0:1025, 0:1025] * 2.0 - 1024; off = np.maximum(np.maximum(np.abs(x) - 256, np.maximum(-312 - z, z - 264)), 0); wide, aspect = rough.steepness(h, 12); near, _ = rough.steepness(h, 4)
    u = .66 * rough.field(r, 30.0) + .34 * rough.field(r, 90.0); stony = np.clip(.16 + .36 * rough.ease(wide, 24, 40) + .22 * rough.field(r, 40.0), 0, 1); ks = np.interp(np.clip(wide, 0, 48), q["slope"], np.arange(len(q["slope"]))); gentle = 1 - rough.ease(wide, 9, 20); add = np.zeros_like(h)
    for b, table, gain in ((4, "4", .8), (8, "8", .95), (16, "8", 1.55), (32, "8", 2.2)):
        share = np.clip(ndtr((u + .35 * rough.field(r, 4.0 * b)) / 1.02), .03, .97); kq = np.interp(share, q["share"], np.arange(len(q["share"]))); w = np.exp(nd.map_coordinates(np.log(np.array(q["bands"][table])), [ks, kq], order=1, mode="nearest")) * gain * (1 - .55 * gentle) * (1 + 1.3 * rough.ease(wide, 19, 33))
        have = rough.spread(rough.measure(h + add, b), 8); t = rough.invent(b, r, wide, aspect, stony, 1 - stony); t = t / t.std(); add = add + t * np.sqrt(np.maximum(w * w - .6 * have * have, 0))
    add = 2.2 * np.tanh(add / 2.2); add *= 1 - rough.ease(near, 50, 58); floor = 1 - rough.ease(wide, 1.5, 5); add *= 1 - .75 * floor; add *= rough.ease(1024 - np.maximum(np.abs(x), np.abs(z)), 0, 160); return add, off

if __name__ == "__main__":
    now = sys.argv[1]; bare = now + "/middle-bare.f32"; f = now + "/middle.f32"
    h = np.fromfile(bare if os.path.exists(bare) and os.path.getmtime(bare) > os.path.getmtime(f) else f, "<f4").reshape(1025, 1025).astype(float); a, off = middle(h); h.astype("<f4").tofile(bare); (h + a).astype("<f4").tofile(f); os.utime(bare)
    for lo, hi in ((1, 60), (60, 200), (200, 760)): s = (off >= lo) & (off < hi); print(f"roughness {lo} to {hi} m outside the fine ground: spread {a[s].std():.2f} m, largest {np.abs(a[s]).max():.2f} m", flush=True)
