import json
import os
import sys
import time

import numpy as np
from scipy import ndimage, special

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from fabric import SIZES, field, noise, weave

REAL = json.load(open(HERE + "/fabric.json"))
N, STEP = 1024, 0.04
WIDE = N * STEP
F = np.fft.fftfreq(N, STEP)
R = np.hypot(F[:, None], F[None, :])
KINDS = ["foot", "turf", "trod", "scree", "rock", "wash"]


def blur(h, size):
    return ndimage.gaussian_filter(h, size / STEP, mode="wrap")


def unit(q):
    return (q - q.mean()) / q.std()


def band(rng, low, high, power=2.0, turn=0.0, long=1.0):
    r = R
    if long != 1:
        c, s = np.cos(turn), np.sin(turn)
        a, b = F[None, :] * c + F[:, None] * s, F[:, None] * c - F[None, :] * s
        r = np.hypot(a * long, b)
    w = np.where(r > 0, np.maximum(r, 1e-6) ** -power, 0) * np.exp(-(1 / np.maximum(r * high, 1e-6)) ** 4) * np.exp(-(r * low) ** 4)
    return unit(np.fft.ifft2(np.fft.fft2(rng.standard_normal((N, N))) * w).real)


def pull(h, dx, dz):
    z, x = np.mgrid[0:N, 0:N].astype(float)
    return ndimage.map_coordinates(h, [z - dz / STEP, x - dx / STEP], order=1, mode="wrap")


def patch(rng, size, spread, floor=0.0):
    q = band(rng, size * 0.35, size * 3, 1.6)
    return floor + (1 - floor) * np.exp(spread * q - spread * spread / 2)


def skin(rng, slope, spread=0.65, low=0.07, high=3.2, lump=0.45, lean=0.8, way=0.0, long=1.0):
    h = np.zeros((N, N))
    L = high
    shared = patch(rng, 3.0, spread * 0.75)
    while L > low:
        a = band(rng, L * 0.45, L, 1.0, way + rng.normal(0, 0.25), long)
        b = -np.abs(band(rng, L * 0.5, L * 1.6, 1.0))
        q = (1 - lump) * a - lump * unit(b)
        own = patch(rng, max(L * 5, 0.5), spread * 0.75)
        h += unit(q) * L * slope * shared * own
        L /= 1.8
    g = lean * 1.5
    m = np.clip(blur(h, 0.08) * g, -0.10, 0.10)
    return pull(h, m * np.cos(way + 1.57), m * np.sin(way + 1.57)) if lean else h


class Stone:
    def __init__(self, rng, size, sort, lie=None):
        self.size = size
        a = size / 2
        self.turn = rng.uniform(0, 2 * np.pi)
        if sort == "bed":
            self.a, self.b, self.c = a, a * rng.uniform(0.35, 0.9), min(a * rng.uniform(0.25, 0.6), 0.55)
            t = [0, 1.05 + rng.normal(0, 0.12), np.pi + rng.normal(0, 0.12), np.pi + 1.05 + rng.normal(0, 0.12)]
            self.sides = [(k, rng.uniform(0.7, 1.1), rng.choice([rng.uniform(4, 12), rng.uniform(0.7, 2.5)])) for k in t]
            self.chips = [(rng.uniform(0, 2 * np.pi), rng.uniform(0.35, 1.0), rng.uniform(0.12, 0.8)) for _ in range(rng.integers(2, 6))]
            tilt = 0.10
        elif sort == "wall":
            self.a, self.b, self.c = a, a * rng.uniform(0.55, 0.95), a * rng.uniform(0.4, 0.75)
            self.sides = [(k * np.pi / 2 + rng.normal(0, 0.12), rng.uniform(0.92, 1.06), rng.uniform(5, 14)) for k in range(4)]
            self.chips = [(rng.uniform(0, 2 * np.pi), rng.uniform(0.75, 1.15), rng.uniform(0.6, 1.8)) for _ in range(rng.integers(1, 4))]
            tilt = 0.22
        elif sort == "slab":
            self.a, self.b, self.c = a, a * rng.uniform(0.55, 0.95), a * rng.uniform(0.16, 0.34)
            n = rng.integers(5, 8)
            t = np.sort(rng.uniform(0, 2 * np.pi / n, n) * 0.7 + np.arange(n) * 2 * np.pi / n)
            self.sides = [(k, rng.uniform(0.75, 1.1), rng.uniform(3, 9)) for k in t]
            self.chips = [(rng.uniform(0, 2 * np.pi), rng.uniform(0.8, 1.2), rng.uniform(0.3, 1.0)) for _ in range(rng.integers(0, 3))]
            tilt = 0.16
        elif sort == "cobble":
            self.a, self.b, self.c = a, a * rng.uniform(0.6, 0.9), a * rng.uniform(0.35, 0.6)
            self.sides, self.chips, tilt = None, None, 0.18
        else:
            self.a, self.b, self.c = a, a * rng.uniform(0.6, 1.0), a * rng.uniform(0.4, 0.85)
            n = rng.integers(4, 8)
            t = np.arange(n) * 2 * np.pi / n + rng.normal(0, 0.3, n)
            self.sides = [(k, rng.uniform(0.7, 1.1), rng.uniform(1.5, 8)) for k in t]
            self.chips = [(rng.uniform(0, 2 * np.pi), rng.uniform(0.45, 1.0), rng.uniform(0.5, 1.6)) for _ in range(rng.integers(2, 5))]
            tilt = 0.28
        self.tilt = rng.normal(0, tilt, 2)
        if lie:
            self.turn = lie[0] + rng.normal(0, 0.16) + np.pi * rng.integers(2)
            self.tilt = self.tilt + np.array([np.cos(lie[0]), np.sin(lie[0])]) * lie[1]

    def top(self, x, z):
        c, s = np.cos(self.turn), np.sin(self.turn)
        u, v = (x * c + z * s) / self.a, (z * c - x * s) / self.b
        if self.sides is None:
            d = 1 - (np.abs(u) ** 2.3 + np.abs(v) ** 2.3)
            y = self.c * np.where(d > 0, np.maximum(d, 0) ** 0.45, -1)
            return y + (self.tilt[0] * x + self.tilt[1] * z) * (d > 0)
        y = self.c + self.tilt[0] * x + self.tilt[1] * z
        for t, far, steep in self.sides:
            y = np.minimum(y, (far - u * np.cos(t) - v * np.sin(t)) * steep * self.b - self.c * 0.2)
        for t, far, steep in self.chips:
            y = np.minimum(y, self.c * 0.95 + (far * 0.8 - u * np.cos(t) - v * np.sin(t)) * steep * self.b)
        return y


def sizes(rng, n, low, high, power):
    k = 1 - power
    return np.sort((low ** k + rng.uniform(0, 1, n) * (high ** k - low ** k)) ** (1 / k))[::-1]


def spots(rng, n, chance):
    c = np.cumsum(chance.ravel())
    i = np.searchsorted(c, rng.uniform(0, c[-1], n))
    return i % N + rng.uniform(0, 1, n), i // N + rng.uniform(0, 1, n)


def lay(rng, soil, size, chance, sort, buried=(0.35, 0.8), stack=0.0, rough=0.006, lie=None):
    top = np.full((N, N), -9.0)
    x, z = spots(rng, len(size), chance)
    wu, wv = band(rng, 0.10, 0.7, 1.2) * 0.075, band(rng, 0.10, 0.7, 1.2) * 0.075
    skin_ = band(rng, 0.09, 0.6, 1.2) * 0.055
    for s, px, pz in zip(size, x, z):
        r = int(np.ceil(s * 0.75 / STEP)) + 1
        i = np.arange(-r, r + 1)
        zz, xx = np.ix_((int(pz) + i) % N, (int(px) + i) % N)
        kind = sort if isinstance(sort, str) else sort[rng.integers(len(sort))]
        q = Stone(rng, s, kind, lie)
        u, v = np.meshgrid((i - px % 1) * STEP, (i - pz % 1) * STEP)
        y = q.top(u + wu[zz, xx] * s, v + wv[zz, xx] * s) + skin_[zz, xx] * min(s, 0.6)
        on = y > 0
        if not on.any():
            continue
        under = soil[zz, xx]
        base = np.median(under[on])
        held = top[zz, xx]
        met = on & (held > under)
        if met.mean() > 0.12 * on.mean() and rng.uniform() > stack:
            continue
        if met.any():
            base = max(base, np.percentile(np.maximum(held, under)[on], 55))
        k = rng.uniform(*buried)
        gx, gz = (under[:, -1] - under[:, 0]).mean() / (2 * r * STEP), (under[-1] - under[0]).mean() / (2 * r * STEP)
        y = np.where(y > -q.c * 0.4, base + y - q.c * (2 * k - 1) * 0.9 - q.c * 0.1 + 0.8 * (gx * u + gz * v), -9)
        top[zz, xx] = np.maximum(held, y)
    grain = band(rng, 0.08, 0.3, 0.8) * rough
    return np.where(top > -5, top + grain, top)


def settle(soil, stone, fill=0.5, way=None, wide=0.09):
    out = np.maximum(stone - soil, 0)
    skirt = blur(np.minimum(out, 0.18), wide) * fill
    if way is not None:
        c, s = np.cos(way) * wide * 1.6, np.sin(way) * wide * 1.6
        skirt = pull(skirt, -c, -s) * 1.5 - pull(blur(np.minimum(out, 0.12), wide) * 0.35 * fill, c, s)
    return np.maximum(soil + skirt, stone)


def groups(rng, size, few, base=0.05):
    q = band(rng, size * 0.5, size * 2.2, 1.2) + 0.6 * band(rng, size * 0.15, size * 0.6, 1.0)
    t = np.quantile(q, 1 - few)
    return base + np.clip((q - t) / (q.std() * 0.6), 0, 1.5)


def terraces(rng, way, gap, tall, wander=0.5):
    z, x = np.mgrid[0:N, 0:N] * STEP
    n = max(1, round(WIDE / gap))
    if abs(np.cos(way)) > 0.5:
        q = z
    else:
        q = x
    p = q / WIDE * n + wander * band(rng, 1.5, 9, 1.6) + 0.12 * band(rng, 0.3, 1.5, 1.4)
    f = p - np.floor(p)
    keep = np.clip(0.4 + 0.5 * band(rng, 1.2, 7, 1.4), 0, 1.2)
    ramp = np.where(f < 0.72, f / 0.72 * 0.25, 0.25 + 0.75 * ((f - 0.72) / 0.28))
    return (ramp - f) * tall * keep


def trail(rng, wide, tall, runs, way):
    z, x = np.mgrid[0:N, 0:N] * STEP
    h = np.zeros((N, N))
    for _ in range(runs):
        q = z if abs(np.sin(way)) < 0.7 else x
        d = q - rng.uniform(0, WIDE) + 0.9 * band(rng, 3, 14, 2.0)
        d = (d + WIDE / 2) % WIDE - WIDE / 2
        w = wide * rng.uniform(0.7, 1.3)
        h -= tall * rng.uniform(0.5, 1.2) * np.exp(-(d / w) ** 2) - tall * 0.25 * np.exp(-((np.abs(d) - 1.7 * w) / (0.6 * w)) ** 2)
    return h


def ease(h, steep):
    i = np.arange(-6, 7)
    far = np.hypot(i[:, None], i[None]) * STEP
    return ndimage.grey_erosion(h, footprint=far <= 6 * STEP, structure=-steep * far, mode="wrap")


def finish(h, most=None, steep=1.7):
    h = blur(ease(h, steep), 0.016)
    h = h - blur(h, 1.3)
    if most:
        h = most * np.tanh(h / most)
    return h


def ground(rng, kind, gain=1.0, turn=None, calm=1.0, grain=1.4):
    turn = rng.uniform(0, np.pi) if turn is None else turn
    h, loud, fine = weave(rng, N, REAL[kind], turn, calm=calm, gain=gain)
    yard = REAL["yard"]["size"]
    floor = sum(grain * yard[k] * noise(rng, N, max(SIZES[k + 1], 0.55), turn, 0.3) for k in range(5))
    return h + floor, loud, fine


def crumbs(rng, soil, stones, count, loud, few, base=0.0, low=0.10, high=0.20, sort="rough"):
    near = blur(np.clip((stones - soil) / 0.05, 0, 1), 0.16) + 0.5 * blur(np.clip((stones - soil) / 0.05, 0, 1), 0.45)
    chance = near * (0.4 + where(loud, few, 0.0)) + base * where(loud, few, 0.0) + 1e-5
    return lay(rng, soil, sizes(rng, count, low, high, 2.8), chance, sort, (0.45, 0.95), 0.7, 0.002)


def where(loud, few, base):
    t = np.quantile(loud, 1 - few)
    return base + np.clip(np.log(loud / t) / np.log(loud / t).std() + 0.3, 0, 2)


def edges(rng, gap, much, wander=0.10, way=0.0, long=1.0):
    q = band(rng, gap * 0.4, gap * 1.7, 2.4, way, long) + wander * band(rng, 0.35, 2.4, 1.6)
    gz, gx = np.gradient(q, STEP)
    slope = blur(np.hypot(gx, gz), 0.25)
    d = q / np.maximum(slope, 0.12)
    along = np.clip(0.9 * band(rng, gap * 0.35, gap * 1.6, 1.8) + much, 0, 1.3)
    along = along * np.clip(slope / np.median(slope) * 2.6 - 1.5, 0, 1)
    return d, along


def beside(d, up, down):
    return np.where(d > 0, np.exp(-(d / up) ** 2), np.exp(-(d / down) ** 2))


def plain(kind, grain):
    q = dict(REAL[kind])
    q["grain"] = [grain * v for v in q["grain"]]
    return q


def ranked(q):
    r = np.empty(q.size)
    r[np.argsort(q, axis=None)] = (np.arange(q.size) + 0.5) / q.size
    return special.ndtri(r).reshape(q.shape)


def crumble(h, hold, rounds=36):
    h = h.astype("f4")
    hold = (hold * STEP).astype("f4")
    ways = [(0, 1, 1.0), (1, 0, 1.0), (1, 1, 1.414), (1, -1, 1.414)]
    for _ in range(rounds):
        move = np.zeros_like(h)
        for dz, dx, far in ways:
            d = h - np.roll(h, (dz, dx), (0, 1))
            over = np.sign(d) * np.maximum(np.abs(d) - hold * far, 0) * 0.11
            move -= over
            move += np.roll(over, (-dz, -dx), (0, 1))
        h += move
    return h.astype(float)


def firm(rng, soil, spread=0.35):
    q = band(rng, 0.10, 1.4, 1.2)
    return soil * np.exp(spread * q)


def tail(d, up, down):
    return np.where(d > 0, np.exp(-np.abs(d) / up), np.exp(-np.abs(d) / down))


def grit(rng, turn, much, mask):
    where_ = np.exp(0.45 * band(rng, 0.8, 6, 1.5) + 0.35 * field(rng, N, 5))
    h = np.zeros((N, N))
    for size, tall in ((0.62, 0.0046), (1.0, 0.0056), (1.7, 0.0072), (3.0, 0.0085)):
        q = noise(rng, N, size, turn + rng.normal(0, 0.3), 0.25)
        h += tall * np.sign(q) * np.abs(q) ** 1.35
    q = noise(rng, N, 1.3, turn, 0.1)
    knob = np.clip(q - 1.5, 0, 1.4) * 0.030 - np.clip(-q - 1.9, 0, 1.0) * 0.016
    return much * where_ * (h + knob) * (1 + 0.7 * np.clip(mask, 0, 1))


def nap(rng, base, turn, mask):
    yard = REAL["yard"]["size"]
    way = turn + 0.35 * rng.normal()
    return base * sum(yard[k] * noise(rng, N, SIZES[k + 1], way, 0.3) for k in range(2, 6)) * np.exp(0.4 * band(rng, 1.0, 6, 1.6))


def story(rng, base, rough, gap, much, tall, up, down, stones, sort, amount=1.0, low=0.14, high=0.75, quiet=0.10, soil=1.0, swell=0.0, long=1.0, lie=None, rim=1.6, gritty=1.0):
    turn = rng.uniform(0, np.pi)
    d, along = edges(rng, gap, much, 0.10, turn, long)
    d = d + 0.16 * band(rng, 0.25, 1.6, 1.4)
    near = along * (0.6 * beside(d, up, down) + 0.4 * tail(d, up * 1.5, down * 1.5))
    fray = np.exp(0.6 * field(rng, N, 6))
    mask = quiet * np.exp(0.45 * field(rng, N, 30)) + np.clip(near * fray, 0, 1.2) + 0.25 * np.clip(along * tail(d, 4 * up, 4 * down) * fray, 0, 1)
    h, loud, fine = weave(rng, N, plain(rough, 0.9), turn, gain=amount)
    h = np.tanh(h * mask / 0.35) * 0.35
    lift = tall * np.exp(0.5 * band(rng, 1.2, 6, 1.6))
    ragged = d + 0.10 * band(rng, 0.10, 0.9, 0.9) + 0.5 * h
    t = np.clip(ragged / 0.26 + 1, 0, 1)
    h = h + along * lift * t * np.exp(-np.maximum(d, 0) / (3.0 * up))
    h = crumble(h, firm(rng, soil) * (1 + (rim - 1) * np.clip(near * 1.3, 0, 1)))
    where_ = along ** 1.5 * (0.3 + where(loud, 0.3, 0.0))
    s = lay(rng, h, sizes(rng, stones, low, high, 2.5), np.maximum(where_ * beside(d + 0.25, up * 0.4, down * 0.6) - 0.03, 0), sort, (0.5, 0.95), 0.3, 0.003, (turn, lie) if lie else None)
    h = np.maximum(h, s)
    s = lay(rng, h, sizes(rng, int(stones * 3.5), 0.08, max(low, 0.12) * 1.25, 2.2), np.maximum(where_ * tail(d + 0.2, up * 0.6, down * 0.9) - 0.10, 0) * np.exp(0.8 * field(rng, N, 5)), "rough", (0.45, 0.9), 0.4, 0.002)
    h = np.maximum(h, s)
    h = crumble(h, 1.7 * np.exp(0.35 * band(rng, 0.10, 0.8, 1.2)), 12)
    return h + nap(rng, base, turn, mask) + grit(rng, turn, gritty, mask) + 0.45 * fine * mask + swell * band(rng, 1.0, 5, 1.8)


def close(h, most):
    h = blur(h, 0.014)
    h = h - blur(h, 1.3)
    return most * np.tanh(h / most)


def foot(rng, much):
    return close(story(rng, 1.6, "rough", 14.0, 0.45 + 0.1 * much, 0.16, 0.40, 0.75, int(1500 * much), ["rough", "slab", "wall"], 1.0, 0.12, 0.60, quiet=0.13, swell=0.006, gritty=0.20), 0.7)


def turf(rng, wild):
    return close(story(rng, 2.0, "grass", 13.0, 0.5, 0.16 * wild, 0.9, 0.8, int(120 * wild), ["rough", "slab"], 0.9 * wild, 0.12, 0.27, quiet=0.30, soil=1.1, swell=0.012, gritty=0.27) + trail(rng, 0.26, 0.015, 1, 0.1), 0.7)


def trod(rng, worn):
    return close(story(rng, 1.45 * worn ** 0.5, "rough", 22.0, 0.25, 0.06 * worn, 0.35, 0.6, int(200 * worn), ["slab", "rough"], 0.6 * worn, 0.10, 0.25, quiet=0.07, swell=0.006, gritty=0.15) + trail(rng, 0.30, 0.010 * worn, 2, 0.1), 0.5)


def field_mix(rng):
    return 0.35 + 0.45 * band(rng, 2.0, 10, 1.8)


def scree(rng, coarse):
    return close(story(rng, 1.6, "rough", 16.0, 0.8, 0.10, 0.35, 2.6, int(6000 * coarse), ["rough", "rough", "slab", "wall"], 1.0 * coarse ** 0.3, 0.13, 0.95 * coarse ** 0.3, quiet=0.12, gritty=0.45), 0.9)


def rock(rng, bare):
    h = story(rng, 1.4, "rough", 7.0, 0.55 + 0.3 * bare, 0.36 * bare, 1.0, 0.6, int(900 * bare), ["bed", "slab", "bed"], 1.2, 0.18, 1.9, quiet=0.14, soil=1.6, long=2.4, lie=0.10, rim=1.9, gritty=0.35)
    return close(h, 0.9)


def wash(rng, wet):
    h = story(rng, 1.5, "rough", 9.0, 0.6, 0.06 * wet, 0.5, 0.9, int(6000 * wet), ["cobble", "cobble", "rough"], 0.45 * wet, 0.10, 0.55, quiet=0.16, soil=0.9, swell=0.012, long=2.6, gritty=0.30)
    return close(h, 0.6)


MAKE = {
    "foot": [(foot, 1.0), (foot, 0.5), (foot, 1.7)],
    "turf": [(turf, 1.0), (turf, 0.7), (turf, 1.35)],
    "trod": [(trod, 1.0), (trod, 0.65), (trod, 1.4)],
    "scree": [(scree, 1.0), (scree, 0.55)],
    "rock": [(rock, 1.0), (rock, 0.45)],
    "wash": [(wash, 1.0), (wash, 0.6)],
}


def make(kind, n):
    f, amount = MAKE[kind][n - 1]
    return f(np.random.default_rng([KINDS.index(kind) + 31, n]), amount).astype("<f4")


if __name__ == "__main__":
    folder = sys.argv[1]
    os.makedirs(folder, exist_ok=True)
    for q in sys.argv[2:]:
        t = time.time()
        kind, n = q.split("-")
        h = make(kind, int(n))
        h.tofile(f"{folder}/{q}.f32")
        print(q, "spread %.3f m, %.2f to %.2f" % (h.std(), h.min(), h.max()), "%.0f s" % (time.time() - t), flush=True)
