import json, os, sys
import numpy as np
from scipy import ndimage as nd
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import drain

def ease(a, b, v): t = np.clip((v - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def calm(h, base, most=0.68):
    shape = h.shape; h = h.astype(float); raw = np.fromfile(f"{base}/land/inner.f32", "<f4").reshape(shape).astype(float); soil = np.fromfile(f"{base}/land/inner-soil.u8", "u1").reshape(shape) * 0.02; hard = np.fromfile(f"{base}/now/inner-hard.u8", "u1").reshape(shape) / 255.0
    wall, house, inside, road, keep, _ = drain.spots(base); house = nd.distance_transform_edt(~house) * 0.5; keep = nd.distance_transform_edt(~keep) * 0.5
    made = nd.gaussian_filter(nd.maximum_filter(np.abs(h - raw), 3), 1.5); broad = nd.gaussian_filter(h, 10); gz, gx = np.gradient(broad, 0.5); slope = np.degrees(np.arctan(np.hypot(gx, gz)))
    soft = ease(0.25, 0.7, nd.gaussian_filter(np.where(hard > 0.4, 0, soil), 1.5)); clear = ease(1.0, 5.0, road) * ease(1.0, 5.0, keep) * ease(1.5, 5.0, house) * ease(1.0, 4.0, wall) * ease(0.9, 0.35, made) * ~inside
    rng = np.random.default_rng(41); patch = nd.gaussian_filter(rng.normal(size=shape), 22); patch /= patch.std(); share = most * soft * ease(5, 17, slope) * (0.9 + 0.12 * np.clip(patch, -1.5, 0.8)); share = nd.gaussian_filter(share, 1.5) * clear
    def middle(v, s): w = np.maximum(soft, 0.02); return nd.gaussian_filter(v * w, s) / nd.gaussian_filter(w, s)
    fine = nd.gaussian_filter(h, 1.0); out = h - share * (fine - middle(h, 9)); out = np.clip(out, h - 1.6, h + 1.6)
    move = out - h; print(f"soil slopes calmed: {(share > 0.2).sum() * 0.25:.0f} m2, moved {np.abs(move[share > 0.2]).mean():.2f} m at the middle, most {np.abs(move).max():.2f} m, cut {np.maximum(-move, 0).sum() * 0.25:.0f} m3, filled {np.maximum(move, 0).sum() * 0.25:.0f} m3"); return out

if __name__ == "__main__":
    base, out = sys.argv[1], sys.argv[2]; calm(np.fromfile(f"{base}/now/shaped.f32", "<f4").reshape(1153, 1025), base).astype("<f4").tofile(out)
