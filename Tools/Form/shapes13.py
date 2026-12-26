import json, sys
import numpy as np
from scipy.interpolate import PchipInterpolator
from scipy.ndimage import map_coordinates
from scipy.spatial import cKDTree

X, Z = np.meshgrid(np.arange(1025) * 0.5 - 256, np.arange(1153) * 0.5 - 312)
CREST = [(-78, 166, 5.0), (-66, 166, 2.5), (-54, 167, 1.8), (-42, 169, 1.35), (-30, 171, 1.7), (-18, 172.5, 2.7), (-6, 173, 2.4), (4, 172, 1.9), (11, 170, 0.9), (16, 168, -1.5)]
HOOK = [(-20, 175, 2.2), (-14, 178.5, 2.3), (-9.5, 183, 1.8), (-8.5, 188, 0.6), (-9.5, 192, -1.6)]
DRAIN = [(-36, 194, -5.0), (-37, 203, -5.15), (-33, 214, -5.3), (-28, 225, -5.45), (-20, 232.5, -5.6), (-10, 235, -5.8), (-2, 236, -6.0), (5, 236.5, -6.5), (12, 237, -7.0), (20, 238, -7.7), (28, 239, -8.6), (34, 240, -9.4)]
BANK = [(44.5, -172.5, -0.2), (46, -169.2, 0.8), (50, -166.4, 1), (55, -165.3, 1), (60, -164.9, 0.9), (64, -166, 0.3), (66, -168, -0.2)]
FOLD = [(62, -170.5), (56, -171), (50, -172), (45, -175), (40, -177.5)]

def at(g, x, z): return map_coordinates(g, [(np.ravel(z) + 312) * 2, (np.ravel(x) + 256) * 2], order=1, mode="nearest").reshape(np.shape(x))
def box(x0, x1, z0, z1): return np.s_[int((z0 + 312) * 2):int((z1 + 312) * 2), int((x0 + 256) * 2):int((x1 + 256) * 2)]
def line(points, gap, smooth=True):
    c = np.asarray(points, float); s = np.r_[0, np.cumsum(np.hypot(*np.diff(c[:, :2], axis=0).T))]; t = np.arange(0, s[-1], gap)
    return np.stack([PchipInterpolator(s, c[:, k])(t) if smooth else np.interp(t, s, c[:, k]) for k in range(c.shape[1])], 1)
def near(q, b): d, i = cKDTree(q[:, :2]).query(np.c_[X[b].ravel(), Z[b].ravel()]); return d.reshape(X[b].shape), i.reshape(X[b].shape)
def side(q, i, b):
    t = np.gradient(q[:, :2], axis=0); t /= np.hypot(*t.T)[:, None]; return t[i, 0] * (Z[b] - q[i, 1]) - t[i, 1] * (X[b] - q[i, 0])
def grain(seed, size, b): return map_coordinates(np.random.default_rng(seed).standard_normal((64, 64)), [(Z[b].ravel() + 400) / size, (X[b].ravel() + 400) / size], order=3, mode="grid-wrap").reshape(X[b].shape)

def ridge(g, road, crest, north, south, wide, amp, seed, half=4.2, cut=1.0):
    b = box(-100, 60, 130, 245); q = line(crest, 0.5); s = np.arange(len(q)) * 0.5
    bow = map_coordinates(np.random.default_rng(seed + 9).standard_normal(64), [s / 11 + 5], order=3) * amp * 3; hump = map_coordinates(np.random.default_rng(seed + 19).standard_normal(64), [s / 7 + 5], order=3) * amp * 0.7
    q[:, 1] += bow; q[:, 2] += np.maximum(hump, -0.25); d, i = near(q, b); old = g[b]; e = np.maximum(0, d - wide * (1 + 0.5 * grain(seed + 2, 12, b)).clip(0.4, 2))
    v = (1 + 0.22 * grain(seed + 3, 14, b)).clip(0.75, 1.5); w = np.where(side(q, i, b) > 0, 1, -1) * d; k = (0.5 + 0.5 * np.tanh(w / 2)); k = (k * south + (1 - k) * north) * v; y = np.full(d.shape, -99.0); far = d < 45
    for p in q[::2]: y[far] = np.maximum(y[far], p[2] - np.maximum(0, np.hypot(X[b][far] - p[0], Z[b][far] - p[1]) - wide) / k[far])
    y += (grain(seed, 9, b) * amp + grain(seed + 50, 4, b) * amp * 0.5 + grain(seed + 51, 2, b) * amp * 0.2) * np.clip(1 - e / 16, 0, 1)
    r = road[np.argsort(road[:, 1])]; rx = np.interp(Z[b], r[:, 1], r[:, 0]); off = np.abs(X[b] - rx)
    y = np.minimum(y, at(g, rx, Z[b]) + np.maximum(0, off - half - 0.5 * grain(seed + 4, 5, b).clip(0, 2)) / (cut * (1 + 0.15 * grain(seed + 5, 6, b)).clip(0.8, 1.35)))
    f = np.maximum(old, y); gap = np.abs(old - y); f = np.where(gap < 1.2, f + (1.2 - gap) ** 2 / 4.8, f); t = np.clip((17.5 - X[b] + 1.2 * grain(seed + 6, 6, b)) / 6, 0, 1); f = old + (f - old) * t * t * (3 - 2 * t)
    o = g.copy(); o[b] = np.where(off < half + 0.3, old, f); return o

def drain(g, road):
    b = box(-60, 45, 175, 250); q = line(DRAIN, 0.25, False); q[:, 0] += np.sin(np.arange(len(q)) * 0.25 / 6.5) * 1.1 * np.clip((q[:, 1] < 230) * 1.0, 0, 1); d, i = near(q, b); r = road[np.argsort(road[:, 1])]; off = np.abs(X[b] - np.interp(Z[b], r[:, 1], r[:, 0]))
    slope = (3.5 + 1.2 * grain(31, 8, b)).clip(2.5, 7) + 6.5 * np.clip((6 - off) / 2.5, 0, 1); h = g[b] - np.maximum(0, g[b] - q[i, 2] - np.maximum(0, d - 0.7) / slope) * np.clip((9 - d) / 5, 0, 1)
    lift = np.clip(1 - d / 14, 0, 1) * np.clip((-20 - X[b]) / 5, 0, 1) * np.clip((224 - Z[b]) / 6, 0, 1) * np.clip((Z[b] - 184) / 6, 0, 1)
    o = g.copy(); o[b] = h + np.maximum(0, q[i, 2] + d * 0.02 - h) * np.clip(lift * 3, 0, 1); return o

def wood(g, up=2.3, dig=0.8):
    b = box(34, 80, -190, -150); q = line(BANK, 0.25); d, i = near(q, b); rise = q[i, 2] * up; r = np.maximum(rise, 0.2)
    k = np.clip(1 - np.maximum(0, d - 0.6) / (np.where(side(q, i, b) > 0, 2.6, 1.7) * r), 0, 1); y = rise * k; y = y * y * (3 * rise - 2 * y) / r ** 2 + grain(11, 3.5, b) * 0.16 * k
    f = line(FOLD, 0.25, False); a, _ = near(f, b); a = np.clip(1 - a / 4.5, 0, 1); o = g.copy(); o[b] = g[b] + np.maximum(y, 0) - dig * a * a * (3 - 2 * a); return o

def shape(g, road):
    g = ridge(np.asarray(g, float), road, CREST, 3.6, 2.0, 1.6, 0.35, 3); g = ridge(g, road, HOOK, 2.2, 2.0, 1.0, 0.2, 5)
    return wood(drain(g, road))

if __name__ == "__main__":
    ground, plan, out = sys.argv[1:4]; road = next(np.array([q[:2] for q in r["points"]], float) for r in json.load(open(plan))["roads"] if r["name"] == "crown")
    shape(np.fromfile(ground, "<f4").reshape(1153, 1025), road).astype("<f4").tofile(out)
