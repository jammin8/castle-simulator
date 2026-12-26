import json, sys, numpy as np
from scipy import ndimage, sparse
from scipy.sparse.linalg import spsolve
from scipy.interpolate import RBFInterpolator
root, out = sys.argv[1], sys.argv[2]
plan = json.load(open(root + "/plan/plan.json"))
raw = np.fromfile(root + "/seed/valley.raw", dtype="<u2", count=512 * 576).reshape(576, 512) / 200.0 - 40
dist = np.fromfile(root + "/seed/distance.raw", dtype="<u2").reshape(192, 171) / 8.0 - 100
xs = np.arange(1025) * 0.5 - 256; zs = np.arange(1153) * 0.5 - 312
X, Z = np.meshgrid(xs, zs)
def sample(grid, x0, z0, step, x, z, order=1):
    return ndimage.map_coordinates(grid, [(z - z0) / step, (x - x0) / step], order=order, mode="nearest")
old = sample(ndimage.gaussian_filter(raw, 1.6), -256, -312, 1.0, X, Z, 3)
rng = np.random.default_rng(5)
def noise(x, z, size, seed, octaves=4):
    r = np.random.default_rng(seed); total = 0; amp = 1; norm = 0
    for k in range(octaves):
        g = r.standard_normal((256, 256)); a = 0.6 + k
        u = (x * np.cos(a) + z * np.sin(a)) / size; v = (z * np.cos(a) - x * np.sin(a)) / size
        total = total + amp * ndimage.map_coordinates(g, [v % 255, u % 255], order=3, mode="grid-wrap"); norm += amp; amp *= 0.5; size *= 0.5
    return total / norm
def segment(points, x, z):
    best = np.full(x.shape, 1e9); val = np.zeros(x.shape + (len(points[0]) - 2,))
    for a, b in zip(points, points[1:]):
        dx, dz = b[0] - a[0], b[1] - a[1]
        t = np.clip(((x - a[0]) * dx + (z - a[1]) * dz) / (dx * dx + dz * dz), 0, 1)
        d = np.hypot(x - a[0] - t * dx, z - a[1] - t * dz); m = d < best
        best = np.where(m, d, best)
        for q in range(2, len(a)): val[..., q - 2] = np.where(m, a[q] + (b[q] - a[q]) * t, val[..., q - 2])
    return best, val
def dense(points, gap):
    o = []
    for a, b in zip(points, points[1:]):
        n = max(1, int(np.hypot(b[0] - a[0], b[1] - a[1]) / gap))
        o += [[a[q] + (b[q] - a[q]) * k / n for q in range(len(a))] for k in range(n)]
    return o + [list(points[-1])]
pts = []
def anchor(x, z, y, w=0): pts.append((x, z, y, w))
for k, (x, z, r, y) in plan["zones"].items():
    if 11 <= int(k) <= 18: continue
    anchor(x, z, y)
    for a in range(6): anchor(x + 0.55 * r * np.cos(a * 1.047), z + 0.55 * r * np.sin(a * 1.047), y)
for s in plan["streams"]:
    for p in dense(s, 9):
        if abs(p[0]) < 250 and -300 < p[1] < 260: anchor(p[0], p[1], p[2] + 0.3)
for p in dense(plan["ravine"], 6): anchor(p[0], p[1], p[2])
for road in plan["roads"]:
    if road["name"] in ("west", "crown", "east", "postern", "water"): continue
    for p in dense(road["points"], 8):
        if abs(p[0]) < 250 and -300 < p[1] < 260: anchor(*p[:3])
for x, z, y in [(0, 60, .3), (0, 45, .5), (-40, 45, 1), (40, 45, -.2), (-45, 60, .4), (50, 60, -1), (0, 110, -.8), (40, 100, -3), (-40, 95, -1.5)]: anchor(x, z, y)
for x, z in [(gx, gz) for gx in range(-240, 256, 24) for gz in range(-300, 260, 24)]:
    if gx_far := (x < -140 or x > 145 or z < -175 or z > 110): anchor(x, z, float(sample(old, -256, -312, .5, np.array([x]), np.array([z]))[0]))
p = np.array(pts); _, keep = np.unique(np.round(p[:, :2]), axis=0, return_index=True); p = p[keep]
detail = old - ndimage.gaussian_filter(old, 40)
rbf = RBFInterpolator(p[:, :2], p[:, 2], neighbors=48, smoothing=0.5, kernel="thin_plate_spline")
cx, cz = np.arange(-256, 257, 4.0), np.arange(-312, 265, 4.0)
CX, CZ = np.meshgrid(cx, cz)
V = sample(rbf(np.c_[CX.ravel(), CZ.ravel()]).reshape(CX.shape), -256, -312, 4.0, X, Z, 3)
near = np.clip(1 - np.maximum(np.maximum(np.abs(X) - 118, 0), np.maximum(-150 - Z, Z - 70)) / 60, 0, 1); near = near * near * (3 - 2 * near)
V = V * near + old * (1 - near)
inside = [(p[0], p[1], y) for k, (x, z, r, y) in plan["zones"].items() if 11 <= int(k) <= 18 for p in [(x, z)]] + [(-44, 0, 6.4), (44, -4, 4.2), (0, 0, 5.2), (-30, 1, 6), (30, 0, 4.2), (-51, -30, 7.2), (-53, -46, 12), (-48, -80, 14.4), (-45, -96, 15.8), (45, -98, 14.6), (49, -76, 12.4), (54, -52, 11), (51, -34, 6.4), (48, -14, 4.6), (-20, -58, 17), (20, -58, 16.8), (20, -84, 17.6), (-19, -84, 17.4), (12, -70, 17.4), (-30, -39, 7.4), (30, -39, 6.6), (0, -39, 7.2), (-30, -46, 12.2), (0, -46, 12.2), (30, -46, 11.8)]
q = np.array(inside); S = RBFInterpolator(q[:, :2], q[:, 2], smoothing=1.0)(np.c_[CX.ravel(), CZ.ravel()]).reshape(CX.shape); S = sample(S, -256, -312, 4.0, X, Z, 3)
from PIL import Image, ImageDraw
im = Image.new("L", (1025, 1153)); ImageDraw.Draw(im).polygon([((x + 256) * 2, (z + 312) * 2) for x, z in plan["ring"]], fill=1); mask = np.array(im) > 0
d = np.where(mask, -ndimage.distance_transform_edt(mask), ndimage.distance_transform_edt(~mask)) * 0.5
lip = 2.6 + 2.2 * noise(X, Z, 14, 7, 3) + 0.8 * noise(X, Z, 5, 9, 2)
south = np.clip((Z + 6) / 10, 0, 1) * np.clip((52 - np.abs(X)) / 8, 0, 1)
drop = np.maximum(S - V, 0.3)
steep = 0.34 + 0.16 * noise(X, Z, 20, 11, 2)
width = drop * np.clip(steep, 0.12, 0.9) + 0.6
t = np.clip((d - np.maximum(lip, 1.6)) / width, 0, 1)
prof = 1 - t * t * (3 - 2 * t)
cliff = V + (S - V) * prof
tail = V + (S - V) * np.clip(1 - (d - 1.5) / 30, 0, 1) ** 1.35
low = np.clip((1.4 + 1.3 * noise(X, Z, 13, 21, 3)), 0, 3.2)
rock = tail - low * np.clip((d - np.maximum(lip * .6, 1.2)) / (0.5 + low * 0.5), 0, 1) * np.clip(1 - (d - 3) / 20, 0, 1)
g = np.full(X.shape, 1e9)
for k in ("0", "1", "2"):
    gx, gz = plan["gates"][k]["at"]; g = np.minimum(g, np.maximum(np.abs(X - gx) - 6, 0) + np.maximum(-(Z - gz), 0) * .2)
open_ = np.clip(g / 5, 0, 1); rock = tail * (1 - open_) + rock * open_
Hh = np.where(d <= 0, S, cliff * (1 - south) + rock * south)
Hh = np.where(d > 0, np.maximum(np.minimum(Hh, np.maximum(S, V)), np.minimum(V, S)), Hh)
rough = 0.35 * noise(X, Z, 9, 31, 4) + 0.8 * noise(X, Z, 34, 33, 2)
slope = np.hypot(*np.gradient(ndimage.gaussian_filter(Hh, 2), 0.5))
flat = np.clip((Z - 4) / 14, 0, 1) * np.clip((56 - np.abs(X)) / 12, 0, 1) * np.clip((84 - Z) / 12, 0, 1)
Hh = Hh + rough * np.clip(slope * 1.6, 0.12, 1.2) * (1 - 0.6 * flat) * np.where(d <= 0, 0.35, 1)
for s in plan["streams"]:
    e, v = segment(s, X, Z); y, w = v[..., 0], v[..., 1] * 1.25 + 0.35 * noise(X, Z, 7, 41, 2)
    bank = y + np.clip((e - w) / 1.2, 0, 1) * 0.55 + np.maximum(e - w - 1.4, 0) * (0.55 + 0.35 * noise(X, Z, 11, 43, 2)) + np.clip(e / np.maximum(w, .4), 0, 1) ** 2 * 0.35
    Hh = np.where(e < 26, np.minimum(Hh, bank), Hh)
hard = np.clip((np.hypot(*np.gradient(ndimage.gaussian_filter(Hh, 1.2), 0.5)) - 0.62) / 0.5, 0, 1)
hard = np.maximum(hard, np.clip(1 - np.abs(d - 3) / 6, 0, 1) * np.clip(drop / 3, 0, 1) * (1 - 0.7 * (1 - open_) * south))
Hh.astype("<f4").tofile(out + "/inner.f32"); (hard * 255).astype("u1").tofile(out + "/inner-hard.u8")
mx = np.arange(1025) * 2.0 - 1024; MX, MZ = np.meshgrid(mx, mx)
far = sample(ndimage.zoom(dist, 1, order=1), -1530, -1746, 18.0, MX, MZ, 3)
M = far.copy(); inb = (MX >= -256) & (MX <= 256) & (MZ >= -312) & (MZ <= 264)
e = np.minimum(np.minimum(MX + 256, 256 - MX), np.minimum(MZ + 312, 264 - MZ)); w = np.clip(e / 40, 0, 1)
I = sample(Hh, -256, -312, 0.5, np.clip(MX, -256, 256), np.clip(MZ, -312, 264))
edge = np.clip(1 + e / 90, 0, 1); M = np.where(e > 0, I, I * edge + far * (1 - edge))
M += np.where(e < 0, 3.5 * noise(MX, MZ, 60, 51, 5) * np.clip(-e / 60, 0, 1), 0)
M.astype("<f4").tofile(out + "/middle.f32")
fx = np.arange(513) * 16.0 - 4096; FX, FZ = np.meshgrid(fx, fx)
r = np.hypot(FX, FZ); base = sample(dist, -1530, -1746, 18.0, FX, FZ, 1)
ridge = 260 + 420 * (1 - np.abs(noise(FX, FZ, 900, 61, 5))) - 220 * np.exp(-((FX + 60 * np.sin(FZ / 700)) / 420) ** 2)
k = np.clip((r - 1200) / 1200, 0, 1); (base * (1 - k) + ridge * k).astype("<f4").tofile(out + "/far.f32")
print(Hh.min(), Hh.max(), M.min(), M.max())
