import sys, re, struct
import numpy as np
b = open(sys.argv[1], 'rb').read(); s = open(sys.argv[2]).read()
x0, z0, st = struct.unpack('<3f', b[8:20]); nx, nz, n, co = struct.unpack('<4I', b[20:36]); a = 256
def take(m, t):
    global a
    v = np.frombuffer(b, t, m, a); a += (m * v.itemsize + 63) // 64 * 64; return v
start = take(nx * nz + 1, '<u4').astype(np.int64); y = take(n, '<f4'); take(n, '<u4'); area = take(n, '<u4'); [take(n, 'u1') for _ in range(4)]; take(co * 3, '<f4'); region = take(co, '<u4')
cell = np.repeat(np.arange(nx * nz), np.diff(start)); X = x0 + (cell % nx + .5) * st; Z = z0 + (cell // nx + .5) * st
R = np.where(area < co, region[np.minimum(area, co - 1)], 2**32 - 1)
N = r'(-?[\d.]+)'; S = r'Spot\(' + N + ', ' + N + r'\)'
def block(name):
    i = s.index('static let ' + name); j = s.index('\n    static ', i + 5) if '\n    static ' in s[i + 5:] else len(s); return s[i:j]
P = []
for g, x, z, u, v in re.findall(r'(\d+): \(' + S + ', ' + S + r'\)', block('gateFaces')):
    x, z, u, v = map(float, (x, z, u, v)); h = float(re.search(rf'\b{g}: ' + N, block('gateSills')).group(1))
    P.append((f'gate {g} outside', x + 1.5 * u, z + 1.5 * v, 1.2, h - 2.5, h + 2.5))
at = {m[0]: (float(m[1]), float(m[2])) for m in re.findall(r'Gate\(id: (\d+),.*?at: ' + S, block('gates'))}
for g, (x, z) in at.items():
    h = float(re.search(rf'\b{g}: ' + N, block('gateSills')).group(1)); P.append((f'gate {g} middle', x, z, 1.2, h - 2.5, h + 2.5))
for i, q in enumerate(re.findall(S, block('camp'))): P.append((f'camp {i}', float(q[0]), float(q[1]), 3.0, -99, 999))
for i, l in enumerate(block('starts').split('\n')[1:]):
    for k, q in enumerate(re.findall(S, l)): P.append((f'start {i}/{k}', float(q[0]), float(q[1]), 1.0, -99, 999))
q = re.search(S, block('tent')); P.append(('tent', float(q[1]), float(q[2]), 3.0, -99, 999))
for i, name, x, z, h, e in re.findall(r'Zone\(id: (\d+), name: "(.*?)", at: ' + S + r'.*?height: ' + N + r'.*?engines: (\w+)', block('zones')): P.append((f'zone {i} {name}' + (' (machines)' if e == 'true' else ''), float(x), float(z), 2.0, float(h) - 4, float(h) + 4))
c = [(float(m[0]), float(m[1])) for m in re.findall(S, block('gateFaces'))[::2]]; mid = np.mean(c, 0)
for w, x, z, u, v in re.findall(r'(\d+): \(' + S + ', ' + S + r'\)', block('scaling')):
    p, q = np.array([float(x), float(z)]), np.array([float(u), float(v)]); d = (q - p) / np.hypot(*(q - p)); o = np.array([-d[1], d[0]]); o *= np.sign(((p + q) / 2 - mid) @ o); L = np.hypot(*(q - p))
    for f in np.linspace(.1, .9, 5):
        k = p + (q - p) * f; near = (np.hypot(X - k[0], Z - k[1]) < 1.0); top = y[near & (R == 0)].max() if (near & (R == 0)).any() else 999; e = k + o * 4
        P.append((f'ladder foot wall {w} at {f:.1f}', e[0], e[1], 1.5, top - 14, top - 4))
bad = 0
for name, x, z, r, lo, hi in P:
    if abs(x) > 191 or not -239 < z < 289: print('  outside the grid', name); continue
    m = (np.hypot(X - x, Z - z) < r) & (y > lo) & (y < hi); ok = (m & (R == 0)).any()
    if not ok: bad += 1; print(f'  FAIL {name} ({x:.1f}, {z:.1f}):', 'no floor' if not m.any() else f'floor at {np.median(y[m]):.1f}, cut off')
print(f'{len(P)} places of Site, {bad} not reachable on foot'); print('PASSED' if not bad else 'FAULTS'); sys.exit(bool(bad))
