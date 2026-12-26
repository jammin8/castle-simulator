import os, sys
import numpy as np
from PIL import Image

STEP, TIMES, LEAST, JOINED, TONE = 8 / 255, 4.0, 0.0015, 3, 0.02

def linear(path):
    a = np.asarray(Image.open(path).convert('RGB'), np.float32) / 255
    a = np.where(a <= 0.04045, a / 12.92, ((a + 0.055) / 1.055) ** 2.4)
    return a @ np.array([0.2126, 0.7152, 0.0722], np.float32)

def shown(a):
    return np.where(a <= 0.0031308, a * 12.92, 1.055 * np.maximum(a, 1e-9) ** (1 / 2.4) - 0.055)

def blocks(a, n):
    h, w = a.shape[0] // n * n, a.shape[1] // n * n
    return a[:h, :w].reshape(h // n, n, w // n, n).mean((1, 3))

def largest(mask):
    best, todo = 0, set(zip(*np.nonzero(mask)))
    while todo:
        stack, size = [todo.pop()], 0
        while stack:
            y, x = stack.pop()
            size += 1
            for q in ((y + j, x + i) for j in (-1, 0, 1) for i in (-1, 0, 1)):
                if q in todo:
                    todo.remove(q)
                    stack.append(q)
        best = max(best, size)
    return best

def judge(frames, names):
    found = []
    tone = [blocks(f, 16) for f in frames]
    step = np.array([np.abs(b - a) for a, b in zip(tone, tone[1:])])
    for i in range(len(step)):
        near = step[max(0, i - 15):i + 16]
        hot = step[i] > np.maximum(LEAST, TIMES * np.median(near, 0))
        if hot.any():
            y, x = np.unravel_index(np.argmax(np.where(hot, step[i], 0)), hot.shape)
            found.append((i + 1, f'{names[i + 1]}: square {x * 16},{y * 16} jumps by {step[i][y, x]:.4f}, usual there {np.median(near, 0)[y, x]:.4f}'))
    seen = [shown(f) for f in frames]
    for i in range(3, len(seen) - 2):
        once = np.abs(seen[i] - seen[i - 1]) > STEP
        if once.sum() < JOINED:
            continue
        stays = np.abs(np.mean(seen[i:i + 3], 0) - np.mean(seen[i - 3:i], 0)) > STEP
        size = largest(once & stays)
        if size >= JOINED:
            y, x = np.argwhere(once & stays)[0]
            found.append((i, f'{names[i]}: {size} joined pixels change at once and stay, near {x},{y}'))
    first, last = np.mean(frames[:3], 0), np.mean(frames[-3:], 0)
    fine = blocks(first, 8)
    fine = fine[:fine.shape[0] // 2 * 2, :fine.shape[1] // 2 * 2]
    four = np.stack([fine[j::2, i::2] for j in (0, 1) for i in (0, 1)])
    a, b = four.mean(0), blocks(last, 8)[:fine.shape[0], :fine.shape[1]]
    b = np.stack([b[j::2, i::2] for j in (0, 1) for i in (0, 1)]).mean(0)
    lit = (a > 0.002) & (four.max(0) < 1.25 * four.min(0))
    drift = np.where(lit, np.abs(b - a) / np.maximum(a, 0.002), 0)
    return found, float(drift.max()), int((drift > TONE).sum()), int(lit.sum())

def planted():
    rng, y, x = np.random.default_rng(7), *np.mgrid[0:256, 0:256].astype(np.float32)
    grain = 1 + 0.06 * np.sin(x * 0.9) * np.sin(y * 0.7)
    def picture(k, fault):
        r = 60 - k / 100 + (-1 if fault == 'swap' and k >= 60 else 0)
        man = np.clip(r - np.hypot(x - 128, y - 128) + 0.5, 0, 1)
        a = 0.02 + man * 0.16 * grain * (1.03 if fault == 'tone' and k >= 60 else 1)
        if fault == 'prop' and k < 60: a[30:32, 30:32] = 0.12
        out = np.clip(shown(a) * 255 + rng.uniform(0, 1, a.shape), 0, 255).astype(np.uint8) / 255
        return np.where(out <= 0.04045, out / 12.92, ((out + 0.055) / 1.055) ** 2.4).astype(np.float32)
    good = True
    for fault in ('none', 'swap', 'prop', 'tone'):
        found, worst, off, _ = judge([picture(k, fault) for k in range(100)], [str(k) for k in range(100)])
        at = sorted({i for i, _ in found})
        right = at == ([] if fault == 'none' else [60]) and (off > 0 if fault == 'tone' else off == 0 if fault == 'none' else True)
        good &= right
        print(f'{fault:5s} found at {at}, tone off in {off} squares, worst {worst * 100:.1f} % {"PASS" if right else "FAIL"}')
    sys.exit(0 if good else 1)

if len(sys.argv) != 2: sys.exit('usage: sweep.py <folder of png pictures in name order> | --planted')
if sys.argv[1] == '--planted': planted()
names = sorted(n for n in os.listdir(sys.argv[1]) if n.endswith('.png'))
if len(names) < 40: sys.exit(f'{len(names)} pictures are too few, at least 40')
found, worst, off, lit = judge([linear(os.path.join(sys.argv[1], n)) for n in names], names)
for _, text in found[:40]: print(text)
print(f'{len(names)} pictures, {len(found)} pops; tone first against last: worst square {worst * 100:.1f} %, {off} of {lit} even squares over 2 %')
sys.exit(1 if found or off else 0)
