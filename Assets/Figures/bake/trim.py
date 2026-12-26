import sys, os, pickle, glob, json, struct
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from forge import *
from kits import KITS
from far import coarse
bpy.ops.wm.read_factory_settings(use_empty=True)
W = HOME + "/work/"; PARTS = {}
for f in glob.glob(W + "parts-*.pkl"): PARTS.update(pickle.load(open(f, "rb")))
used = set()
for k in KITS:
    for o in k["slots"].values():
        for x in o:
            if x: used.add(f"{k['people']}/{x}")
for p in PARTS:
    if "/head-" in p or "/beard-" in p: used.add(p)
missing = [u for u in used if u not in PARTS]; print("missing", missing)
n, of = int(sys.argv[-2]), int(sys.argv[-1]); T = {}
for name in sorted(u for u in used if u in PARTS)[n::of]:
    q = PARTS[name]; q = q[1] if q[1] is not None and len(q[1].F) else q[0]
    if q is None or not len(q.F): continue
    for lv in ((2, 3, 4) if name.endswith(('/helm-8', '/helm-9')) else (3, 4)):
        m = coarse(name, q, name.split("/")[0], lv)
        if m is not None: T[(name, lv)] = m
print("coarse", len(T), flush=True)
GAIN = os.path.join(os.path.dirname(os.path.abspath(__file__)), "gain.json"); GAIN = json.load(open(GAIN)) if os.path.exists(GAIN) else {}
AT = np.linspace(0, 1, 513); LIFT = lambda a: .22 + .86 * smooth(.05, .92, a)
for (name, lv), m in T.items():
    k = GAIN.get(f"{name}|{lv}")
    if k: m.ao = np.interp(np.clip(LIFT(m.ao) / k, .24, 1.079), LIFT(AT[26:473]), AT[26:473])
art = np.load(W + "atlas-devices.npz")["C"][:, :, 0]; art = art.astype(np.float32) / (255 if art.dtype == np.uint8 else 1); print("art", art.shape, art.max())
def crest(m):
    d = m.tint == TINT["device"]
    if not d.any(): return m
    x, y = m.UV[d, 0] * ATLAS, m.UV[d, 1] * ATLAS; bits = np.zeros(d.sum(), int); r = 5
    for e in range(8):
        v = np.zeros(d.sum())
        for a in (-r, 0, r):
            for b in (-r, 0, r): v += art[np.clip(y + a, 0, art.shape[0] - 1).astype(int), np.clip(x + b + e * 512, e * 512, e * 512 + 511).astype(int)] / 9
        bits |= (v > .42).astype(int) << e
    m.thin[d] = (bits + .3) / 255; return m
FRONT = lambda m, k, n: 40 <= n <= 64 and m.P[m.F[k]][..., 2].mean() > .06 and np.ptp(m.P[m.F[k]][..., 1]) > .06
GEAR = lambda m, k, n: n <= 66 and m.mat[m.F[k][0, 0]] != MAT["skin"] or m.mat[m.F[k][0, 0]] == MAT["linen"] and n <= 170 and m.P[m.F[k]][..., 1].max() < .6
def HANDS(m, k, n): x = np.abs(m.P[m.F[k]][..., 0]).max(); return x > np.abs(m.P[:, 0]).max() - .02 and np.linalg.norm(np.ptp(m.P[m.F[k]].reshape(-1, 3), 0)) < .30
def facecut(m, n, lv):
    k = (m.mat == MAT["eye"])[m.F[:, 0]]; e, s = carve(m, k), carve(m, ~k)
    if lv: s.P = s.P - s.N * (s.wear * (0, .0035, .0060)[lv] * (s.mat == MAT["skin"]))[:, None]
    return join([s if lv else decimate(s, n - len(e.F)), e])
def apart(m, w, y1): q = m.copy(); q.P[:, 0] += np.sign(q.P[:, 0]) * w * smooth(y1, y1 * .82, q.P[:, 1]); return q
def sides(m, y1):
    x = m.P[m.F][..., 0].mean(1); top = m.P[m.F][..., 1].max(1); lab = np.zeros(len(m.F))
    for y in np.linspace(y1, y1 * .55, 14):
        k = np.where((top < y) & (lab == 0))[0]
        if not len(k): break
        c = pieces(carve(m, np.isin(np.arange(len(m.F)), k))); n = np.bincount(c); mid = np.bincount(c, x[k]) / np.maximum(n, 1); wide = np.bincount(c, np.abs(x[k])) / np.maximum(n, 1); one = (np.abs(mid) > .8 * wide) & ((n > 3) | (wide > .02)); lab[k] = np.where(one[c], np.sign(mid)[c], 0)
    loose = (lab == 0) & (top < y1); lab[loose] = np.where(x[loose] > 0, 1, -1)
    parts = [(carve(m, lab == g), g) for g in (1, -1, 0) if (lab == g).any()]; q = join([a for a, _ in parts]); g = np.concatenate([np.full(len(a.P), b) for a, b in parts])
    q.P[:, 0] = np.where(g, g * np.maximum(g * q.P[:, 0], .004), q.P[:, 0]); R = (q.J >= 18) & (q.J <= 21); L = (q.J >= 14) & (q.J <= 17); q.J = np.where(R & (g > 0)[:, None], q.J - 4, np.where(L & (g < 0)[:, None], q.J + 4, q.J)); return q
def ownleg(m, y1):
    low = m.P[:, 1] < y1; R = (m.J >= 18) & (m.J <= 21); L = (m.J >= 14) & (m.J <= 17); m.J = np.where(R & (low & (m.P[:, 0] > 0))[:, None], m.J - 4, np.where(L & (low & (m.P[:, 0] < 0))[:, None], m.J + 4, m.J)); b = (low & (m.mat == MAT['leather']))[:, None]; m.J = np.where(b & ((m.J == 14) | (m.J == 18)), m.J + 1, m.J); return m
for name in PARTS:
    if "/legs-" in name: PARTS[name] = [m if m is None else ownleg(apart(sides(m, .86 * m.P[:, 1].max()), .12, .60 * m.P[:, 1].max()), .60 * m.P[:, 1].max()) for m in PARTS[name]]
for name in sorted(u for u in used if u in PARTS)[n::of]:
    for lv, m in enumerate(PARTS[name]):
        if m is None or not len(m.F) or (name, lv) in T: continue
        r = ((1, 1, 1) if "/head-" in name else (1, .92, .80) if 'bow' in name.split('/')[1] and '/off-' in name else (1, .74, .80) if any(q in name for q in ("/helm-", "/weapon-", "/off-")) else (1, .80, .62) if '/arms-bare' in name else (.42, .55, .62) if '/arms-' in name else (.42, .485, .62))[lv]
        if lv == 2 and "/off-" in name and (m.tint == TINT["device"]).any():
            full = PARTS[name][0]; k = (full.tint == TINT["device"])[full.F[:, 0]]; rest_ = (m.tint == TINT["device"])[m.F[:, 0]]; T[(name, lv)] = crest(join([carve(full, k)] + ([decimate(carve(m, ~rest_), 40)] if (~rest_).any() else []))); continue
        most = {"head": (9e9, 370, 92), "helm": (9e9, 230 if name.endswith("-14") else 180, 48), "hair": (9e9, 90, 16) if "under" in name else (9e9, 262, 60), "beard": (9e9, 112, 24), "torso": (9e9, 715, 340), "arms": (9e9, 600, 250), "legs": (9e9, 640, 180)}.get(name.split("/")[1].split("-")[0], (9e9,) * 3)[lv]; r = min(r, most / len(m.F))
        if "/back-quiver" in name and lv: r = min(1, (9e9, 9e9, 110)[lv] / len(m.F))
        if ("/hair-" in name or "/beard-" in name) and lv: r = min(1, most / len(m.F))
        if "/head-" in name: T[(name, lv)] = facecut(m, min(len(m.F), max(24, int(len(m.F) * r))), lv); continue
        T[(name, lv)] = crest(decimate(m, max(24, int(len(m.F) * r)), faced(m) if "/head-" in name else None, FRONT if "/helm-" in name else None)) if lv == 2 else decimate(m, max(24, int(len(m.F) * r)), None, GEAR if lv == 1 and any(q in name for q in ("/torso-", "/legs-", "/back-")) else HANDS if "/arms-" in name else FRONT if "/helm-" in name else None)
for name in PARTS:
    if "/legs-" in name: h_ = .60 * PARTS[name][0].P[:, 1].max(); PARTS[name][0] = apart(PARTS[name][0], -.12, h_)
for (name, lv), m in T.items():
    if "/legs-" in name and lv < 3: h_ = .60 * PARTS[name][0].P[:, 1].max(); T[(name, lv)] = m = sides(apart(ownleg(m, h_), -.12, h_), h_ / .60 * .86)
for (name, lv), m in T.items():
    if lv: P0 = PARTS[name][0].P; e = .008 if lv < 3 else .02; m.P = np.clip(m.P, P0.min(0) - e, P0.max(0) + e)
def tucked(m, u, full):
    m = m.copy(); s = m.mat == MAT["skin"]; mid = full.P[full.wear > .9].mean(0); x = np.abs(full.P[full.thin > .8][:, 0]); m.P = np.where((s & (m.wear > .02))[:, None], m.P + (mid - m.P) * (.10 * np.clip(m.wear, 0, 1))[:, None], m.P)
    if len(x): e = s & (np.abs(m.P[:, 0]) > x.min()); m.P[e, 0] = np.sign(m.P[e, 0]) * (x.min() - .003 * u + .12 * (np.abs(m.P[e, 0]) - x.min()))
    return m
for (name, lv), m in list(T.items()):
    if "/head-" in name: T[(name + "-in", lv)] = tucked(m, np.ptp(PARTS[name][0].P[:, 1]) / .3, PARTS[name][0]) if lv < 3 else m
for (name, lv), m in T.items():
    if lv < 3 and ("/weapon-" in name or name.endswith(("off-knife",))): k = np.isin(m.mat, [MAT["steel"], MAT["iron"]]); m.thin[k] = 1
pickle.dump(T, open(W + f"trim-{n}.pkl", "wb")); print("done", len(T))
