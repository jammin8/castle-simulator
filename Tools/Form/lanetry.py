import json, sys, math
import numpy as np
from scipy import ndimage
D, top = sys.argv[1:3]; N = json.load(open(D + '/blind.key.json'))['names']; use = ('Crown gate', 'East gate', 'Lip tower', 'Mill tower', 'Sheep tower', 'Rock turret', 'West gate top', 'wall 0', 'wall towers')
eyes = [];
for l in open(D + '/blind.in'):
    if l[0] == 'E':
        q = l.split(); g = N[int(q[2])]
        if q[1] in '01' and g.startswith(use): eyes.append((int(q[1]), int(q[2]), *map(float, q[3:8])))
E = np.array(eyes)
G = np.fromfile(top, '<f4').reshape(2305, 2049).astype(float); x0, z0 = -60, -12; I = slice(int((z0 + 312) * 4), int((75 + 312) * 4)); J = slice(int((x0 + 256) * 4), int((70 + 256) * 4)); g0 = G[I, J]
Z, X = np.mgrid[z0:75:.25, x0:70:.25]; whole = ndimage.gaussian_filter(ndimage.grey_closing(g0, size=(25, 25)), 3); near = (np.abs(X - 19) < 22) & (Z > 12) & (Z < 60)
def curve(P, r=3):
    P = [np.array(p, float) for p in P]
    for _ in range(r): P = [P[0]] + [a * f + b * (1 - f) for a, b in zip(P, P[1:]) for f in (.75, .25)] + [P[-1]]
    out = [P[0]]
    for a, b in zip(P, P[1:]):
        n = max(1, int(np.hypot(*(b - a)) / .5)); out += [a + (b - a) * k / n for k in range(1, n + 1)]
    return np.array(out)
def build(line, depth, wide, bank):
    if line is None: return g0
    d = np.full(X.shape, 99.); 
    for x, z in line: d = np.minimum(d, np.hypot(X - x, Z - z))
    base = np.where(near, whole, g0); u = np.clip((d - wide / 2) / (depth * .35), 0, 1); s = base - depth * (1 - u)
    if bank: s = s + bank * np.exp(-((d - wide / 2 - depth * .35 - 1.0) / .8) ** 2)
    return s
def seen(S, p, lift):
    h = ndimage.map_coordinates(S, [[(p[1] - z0) * 4], [(p[0] - x0) * 4]], order=1)[0]; t = np.array([p[0], h + lift, p[1]]); d = t - E[:, 2:5]; f = np.hypot(d[:, 0], d[:, 2]); k = E[:, 0]
    ok = (f < np.where(k == 0, 60, 80)) & ((k == 1) | (((d[:, 0] * E[:, 5] + d[:, 2] * E[:, 6]) > f * .819) & (-d[:, 1] < f * .7))); e = E[ok]; d = d[ok]
    if not len(e): return set()
    s = np.linspace(.12, .995, 220)[:, None]; px, py, pz = e[:, 2] + d[:, 0] * s, e[:, 3] + d[:, 1] * s, e[:, 4] + d[:, 2] * s
    s2 = np.linspace(.9, .999, 60)[:, None]; px, py, pz = np.vstack([px, e[:, 2] + d[:, 0] * s2]), np.vstack([py, e[:, 3] + d[:, 1] * s2]), np.vstack([pz, e[:, 4] + d[:, 2] * s2])
    y = ndimage.map_coordinates(S, [(pz - z0) * 4, (px - x0) * 4], order=1, mode='nearest', cval=-99); clear = ((py > y - .02) | (pz < 8)).all(0); return {int(v) for v in e[clear, 1]}
old = [(20, 56), (20.1, 46), (18.5, 40), (18, 38), (16.2, 29), (17.8, 21), (16.4, 15)]
S1 = [(20, 56), (12, 48), (8, 42), (20, 37), (29, 32), (24, 25), (14, 22), (12, 19), (19.5, 16)]
S2 = [(20, 56), (20, 47), (8, 41), (6, 36), (30, 32), (30, 27), (10, 23), (10, 19.5), (19.5, 17)]
plans = [('as it is', None, 0, 0, 0, old), ('old line 2.0 deep', old, 2.0, 2.0, 0, old), ('old line 2.6 deep', old, 2.6, 2.0, 0, old), ('old line 2.0 and 0.6 bank', old, 2.0, 2.0, .6, old), ('S bend 1.6', S1, 1.6, 2.0, 0, S1), ('S bend 2.0', S1, 2.0, 2.0, 0, S1), ('S bend 2.0 and 0.6 bank', S1, 2.0, 2.0, .6, S1), ('wide S 2.0 and 0.6 bank', S2, 2.0, 2.0, .6, S2)]
for name, line, deep, wide, bank, walk in plans:
    L = curve(walk); S = build(L if line else None, deep, wide, bank); row = []
    for p, a in zip(L[::4], np.gradient(L, axis=0)[::4]):
        n = np.array([-a[1], a[0]]) / (np.hypot(*a) + 1e-9); n = n if n[1] < 0 else -n; q = p + n * .55; row.append((q[1], len(seen(S, q, 1.0)), len(seen(S, q, 1.6))))
    r = np.array(row); print('%-26s' % name, ' '.join('z %d-%d: crouched %.1f, up %.1f, hidden %d%%;' % (a, b, r[m, 1].mean(), r[m, 2].mean(), 100 * (r[m, 1] <= 1).mean()) for a, b in ((44, 56), (30, 44), (20, 30), (14, 20)) for m in [(r[:, 0] >= a) & (r[:, 0] < b)] if m.any()))
