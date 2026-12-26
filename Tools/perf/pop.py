import json, os, sys
import numpy as np
from numpy.lib.stride_tricks import sliding_window_view as windows

def read(path):
    raw = np.fromfile(path, np.uint16)
    if raw.size < 4: sys.exit(path + ': empty')
    columns, rows = int(raw[2]), int(raw[3])
    blocks = columns * rows
    raw = raw[:raw.size // (4 + 2 * blocks) * (4 + 2 * blocks)].reshape(-1, 4 + 2 * blocks)
    return raw[:, 0].astype(int), raw[:, 1], raw[:, 4:4 + blocks].astype(np.float32) / 262144 * 4, raw[:, 4 + blocks:].astype(np.float32), columns

def usual(a, reach=15):
    n = min(2 * reach + 1, len(a) if len(a) % 2 else len(a) - 1)
    m = np.median(windows(a, n, axis=0), axis=-1)
    side = n // 2
    return np.concatenate([np.repeat(m[:1], side, 0), m, np.repeat(m[-1:], len(a) - len(m) - side, 0)])

def spread(mask, columns, reach=2):
    m = mask.reshape(-1, columns)
    out = m.copy()
    for y in range(-reach, reach + 1):
        for x in range(-reach, reach + 1):
            a = np.zeros_like(m)
            a[max(0, y):m.shape[0] + min(0, y), max(0, x):m.shape[1] + min(0, x)] = m[max(0, -y):m.shape[0] + min(0, -y), max(0, -x):m.shape[1] + min(0, -x)]
            out |= a
    return out.ravel()

def judge(path, times=4.0, least=0.0015, gone=3):
    step, still, left, lost, columns = read(path)
    rest = still > 0
    moving = spread((left[rest][2:] > least / 2).sum(0) + (lost[rest][2:] >= gone).sum(0) > 1, columns) if rest.sum() > 6 else np.zeros(left.shape[1], bool)
    step, left, lost = step[~rest], left[~rest], lost[~rest]
    left_usual, lost_usual = usual(left), usual(lost)
    jump = (left > times * left_usual) & (left > least) & ~moving
    leave = (lost >= gone) & (lost > times * lost_usual) & ~moving
    found = []
    for t, b in zip(*np.nonzero(jump | leave)):
        found.append((int(step[t]), int(b % columns) * 16, int(b // columns) * 16, float(left[t, b]), float(left_usual[t, b]), int(lost[t, b]), 'gone' if leave[t, b] else 'jump'))
    return found, len(step), float(np.median(left)), columns, float(moving.mean())

def gather(found, columns, near=48):
    groups = []
    for f in sorted(found):
        for g in groups:
            if g[0][0] == f[0] and any(abs(f[1] - o[1]) <= near and abs(f[2] - o[2]) <= near for o in g): g.append(f); break
        else: groups.append([f])
    return groups

def planted(folder):
    good = True
    clean = judge('%s/pop none.pop' % folder)[0]
    at = lambda f: abs(f[1] - 1416) < 90 and abs(f[2] - 856) < 90
    for name in ('swap', 'vanish', 'tone'):
        found, n, floor, columns, masked = judge('%s/pop %s.pop' % (folder, name))
        here = sorted((f for f in found if at(f)), key=lambda f: -f[3])
        good = good and bool(here)
        print('planted %-7s %s  pictures %s  same place without it: %d alarms, %.0f%% left out' % (name, 'FOUND at difference %.4f (usual %.4f), gone %d' % (here[0][3], here[0][4], max(f[5] for f in here)) if here else 'MISSED', sorted({f[0] for f in here})[:8], sum(1 for f in clean if at(f)), 100 * masked))
    print('all three found' if good else 'the test is not good enough yet')

if __name__ == '__main__':
    if sys.argv[1:2] == ['--planted']: planted(sys.argv[2]); sys.exit()
    for path in sys.argv[1:]:
        found, n, floor, columns, masked = judge(path)
        groups = sorted(gather(found, columns), key=lambda g: -sum(f[3] * 256 + f[5] for f in g))
        steps = len({f[0] for f in found})
        print('%s: %d pictures, %d squares in %d places over %d pictures, usual difference %.5f, %.0f%% of the picture moves by itself and is left out' % (os.path.basename(path)[:-4], n, len(found), len(groups), steps, floor, 100 * masked))
        for g in groups[:12]:
            top = max(g, key=lambda f: f[3] + f[5])
            print('   picture %4d at %4d,%4d  squares %3d  difference %.4f (usual %.4f)  gone %3d  %s' % (top[0], top[1], top[2], len(g), top[3], top[4], sum(f[5] for f in g), top[6]))
