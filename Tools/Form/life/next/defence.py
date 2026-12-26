import math
import numpy as np
from kit import *
from stores import pot, fire
from timber import Bed, Bunch, Manifold, lean, slab


def cobble(r, wide, high, deep, n=7):
    e = TAU * (np.arange(n) + r.uniform(-0.2, 0.2, n)) / n + r.uniform(0, TAU)
    q = np.c_[np.cos(e) * wide / 2, np.sin(e) * deep / 2] * r.uniform(0.92, 1.08, (n, 1))
    low, top = q * r.uniform(0.62, 0.86, (n, 1)), q * r.uniform(0.58, 0.84, (n, 1))
    s, t = r.uniform(-0.16, 0.16, 2), r.uniform(-0.18, 0.18, 2)
    return np.r_[np.c_[low[:, 0], -high / 2 + low @ s, low[:, 1]], np.c_[q[:, 0], high * r.uniform(-0.14, 0.2, n), q[:, 1]], np.c_[top[:, 0], high / 2 + top @ t, top[:, 1]]]


@shape("stones", 4, who="guards", breaks="nothing", weight=260, cover=0.4)
@lean
def stones(k, v):
    a, b, c, g = ((0.46, 0.42, 0.4, 0.21), (0.6, 0.36, 0.3, 0.165), (0.44, 0.4, 0.24, 0.255), (0.3, 0.26, 0.2, 0.15))[v]
    n, away = ((19, 3), (18, 3), (12, 3), (12, 2))[v]
    bed = Bed(1.2, 0.013)
    sizes = np.sort(np.exp(k.r.normal(0, 0.34, n)))[::-1]
    sizes = np.clip(sizes / sizes.mean(), 0.55, 1.75)
    order = [*range(0, n, 3), *range(1, n, 3), *range(2, n, 3)]
    for i, w in enumerate(sizes[order]):
        best = 1e9, None, None
        for go in range(80):
            r, h = math.sqrt(k.r.random()) * 0.95, k.r.uniform(0, TAU)
            s = g * w
            p = cobble(k.r, s * k.r.uniform(1.1, 1.35), s * k.r.uniform(0.56, 0.74), s * k.r.uniform(0.8, 1.05), 7)
            lean_ = 0.0 if go % 3 == 0 else 0.34
            p = p @ (rx(k.r.uniform(-lean_, lean_)) @ rz(k.r.uniform(-lean_, lean_))).T + (math.cos(h) * r * a, 0, math.sin(h) * r * b)
            y, off = bed.rest(p)
            low = y + p[:, 1].min() < 0.01
            y -= min(0.045, 0.3 * s * 0.65) * (0.4 + 0.6 * r) if low else -0.004
            cost = y + p[:, 1].mean() + c * r ** 2 + 0.45 * off - 0.1 * s
            if cost < best[0]:
                best = cost, p + (0, y, 0)
        bed.put(best[1])
        k.hull(best[1])
    for i in range(away if k.near else 0):
        h = 0.7 + i * 2.1 + v
        s = g * k.r.uniform(0.5, 0.72)
        p = cobble(k.r, s * 1.25, s * 0.7, s, 6)
        k.hull(p + (math.cos(h) * (a + 0.2 + 0.08 * i), -p[:, 1].min() - 0.02, math.sin(h) * (b + 0.16 + 0.07 * (i % 2))))


def spear(k, a, b, head=0.24):
    a, b = np.asarray(a, float), np.asarray(b, float)
    d = unit(b - a)
    k.pole(a, b, 0.017, 0.015, "timber", 0.003, 5)
    if k.near:
        k.lathe([(0.013, -0.07), (0.018, 0), (0.026, 0.05), (0, head)], 5, "iron", b, d)


@shape("spears", 3, who="guards", breaks="splinters", weight=40, cover=0.2)
@lean
def spears(k, v):
    if v < 2:
        long = (1.5, 2.1)[v]
        for e in (-1, 1):
            k.beam((e * long / 2, 0, 0.1), (e * long / 2, 1.18, -0.02), 0.07)
            k.beam((e * long / 2, 0.035, -0.28), (e * long / 2, 0.035, 0.34), 0.08, 0.07)
        k.beam((-long / 2 - 0.05, 1.08, 0.0), (long / 2 + 0.05, 1.08, 0.0), 0.05, 0.08)
        k.beam((-long / 2, 0.09, 0.2), (long / 2, 0.09, 0.2), 0.05, 0.09)
        n = (6, 9)[v]
        for i in range(n if not k.far else 2):
            if v == 1 and i in (2, 6):
                continue
            x = -long / 2 + 0.16 + (long - 0.32) * i / (n - 1) + k.j(0.03)
            spear(k, (x, 0.06, 0.25 + k.j(0.02)), (x + k.j(0.07), 2.25 + k.j(0.09), -0.24 + k.j(0.02)))
    else:
        for i in range(6 if not k.far else 1):
            a = i * 1.05
            spear(k, (math.cos(a) * 0.42, 0, math.sin(a) * 0.42), (-math.cos(a) * 0.11, 2.05 + 0.06 * (i % 3), -math.sin(a) * 0.11))
        k.lash((0, 1.62, 0), 0.075, wide=0.09)


def shield(k, at, turn=0.0, tilt=0.0, kind=0):
    with k.at(*at, turn=turn, tilt=tilt):
        if kind == 0:
            wide = lambda t: 0.29 * (1.0 if t < 0.36 else max(0.035, 1 - ((t - 0.36) / 0.64) ** 1.9))
            bend = lambda x, y: -((x / 0.29) ** 2) * 0.075 - 0.02 * (y - 0.45) ** 2
            def face(u, t):
                x, y = (2 * u - 1) * wide(t), 0.9 * (1 - t) - 0.018 * (2 * u - 1) ** 2 * (1 - t)
                return x, y, bend(x, y)
            k.sheet(k.n(7, 5, 2), k.n(7, 5, 3), face, 0.016, "leather")
            if k.near:
                k.tube(np.array([(-0.12, 0.52, bend(0.12, 0.52) - 0.012), (-0.06, 0.53, -0.06), (0.06, 0.53, -0.06), (0.12, 0.52, bend(0.12, 0.52) - 0.012)]), 0.012, 4, "leather")
        else:
            k.lathe([(0, -0.012), (0.37, -0.05), (0.385, -0.04), (0.37, -0.03), (0.1, 0.012), (0.085, 0.06), (0, 0.075)], 13, "leather", (0, 0.385, 0), (0, 0, 1))


@shape("shields", 3, stand="lean", who="guards", breaks="boards", weight=20, cover=0.4)
@lean
def shields(k, v):
    for i in range((3, 4, 1)[v]):
        shield(k, ((0.13, 0.42, 0)[v] * i * (1 if v else 1) - (0.13, 0.62, 0)[v], 0, 0.05 * i if v != 1 else 0.03 * (i % 2)), 0, 0, (0, 1, 0)[v] if i != 2 else 0)


def shaft(wood, iron, feather, a, m, b, out, vanes=(1, 2), head=True):
    a, b = np.asarray(a, float), np.asarray(b, float)
    line = [a, b] if m is None else [a, np.asarray(m, float), b]
    d = unit(b - line[-2])
    u = unit(np.asarray(out, float) - d * (d @ np.asarray(out, float)))
    r = 0.0056
    wood.rod(line, r, u)
    w = np.cross(d, u)
    for i in vanes:
        e = TAU * i / 3 + math.pi * (i == 3)
        q, n = math.cos(e) * u + math.sin(e) * w, math.cos(e) * w - math.sin(e) * u
        feather.tetra(b - d * 0.175 + q * (r + 0.0007), b - d * 0.022 + q * (r + 0.0007), b - d * 0.034 + q * 0.029 + n * 0.0017, b - d * 0.034 + q * 0.029 - n * 0.0017)
    if head:
        d = unit(line[1] - a)
        u = unit(u - d * (u @ d))
        w = np.cross(d, u)
        c = a - d * 0.0004
        iron.tetra(c - d * 0.05, *(c + (math.cos(e) * u + math.sin(e) * w) * 0.0095 for e in (0, TAU / 3, -TAU / 3)))


def bound(k, many=(7, 3), long=0.76, tie=0.36, nose=0.044, waist=0.03, tail=0.063, head=True, ties=1, seed=0):
    if not k.near:
        k.lathe([(nose, -0.03), (waist * 1.2, tie), (tail * 1.2, long)], 6, "timber")
        return
    wood, iron, feather = Bunch(), Bunch(), Bunch()
    at = lambda e, r, y: np.array([math.cos(e) * r, y, math.sin(e) * r])
    for i in range(many[0]):
        e = TAU * (i + k.w.uniform(-0.13, 0.13)) / many[0] + seed
        y = k.w.uniform(-0.016, 0.016)
        t = e + k.w.uniform(-0.12, 0.12)
        shaft(wood, iron, feather, at(e, nose * k.w.uniform(0.88, 1.1), y), at(e, waist, tie), at(t, tail * k.w.uniform(0.92, 1.1), long + y), at(t, 1, 0), (0, 1) if i % 2 else (0, 2), head)
    for i in range(many[1]):
        e = TAU * i / many[1] + 0.4 + seed
        shaft(wood, iron, feather, at(e, tail * 0.24, long - 0.2185), None, at(e, tail * 0.4, long + k.w.uniform(0.0, 0.035)), at(e, 1, 0), (0, 1), False)
    wood.give(k, "timber")
    feather.give(k, "paper")
    iron.give(k, "iron")
    k.lathe([(nose * 0.6, 0.05), (waist * 0.62, tie), (tail * 0.46, long - 0.22)], 5, "timber", turn=seed)
    for j in range(ties):
        a = TAU * np.arange(7) / 7
        r = waist + 0.0148
        k.tube(np.c_[np.cos(a) * r, tie + 0.004 * np.sin(a + j) + (j - (ties - 1) / 2) * 0.015, np.sin(a) * r], 0.0085, 3, "rope", True)


def half(k, r, high, sides=11):
    low = r * 0.9
    if not k.near:
        k.lathe([(low, 0), (r, high)], sides, "timber")
        return
    at = lambda t: low + (r - low) * t ** 0.7
    band = lambda t: [(at(t - 0.035), (t - 0.035) * high), (at(t) + 0.019, (t - 0.008) * high), (at(t) + 0.018, (t + 0.028) * high), (at(t + 0.05), (t + 0.05) * high)]
    e = TAU * np.arange(sides) / sides
    rows = [np.c_[np.cos(e) * q, y + (0.012 * np.sin(e * 3 + 1) + 0.006 * np.cos(e * 5) if y > high * 0.98 else 0 * e), np.sin(e) * q] for q, y in [(low, 0), *band(0.13), *band(0.8), (r, high), (r - 0.022, high), (low - 0.02, 0.12)]]
    k.rings(rows, "timber")


@shape("arrows", 4, who="archers", breaks="splinters", weight=25)
@lean
def arrows(k, v):
    if v == 0:
        half(k, 0.225, 0.43)
        for x, z, tilt, turn, s in ((-0.06, 0.05, 0.12, -0.93, 0.3), (0.07, -0.045, 0.11, 2.2, 1.0)):
            with k.at(x, 0.15, z, turn=turn, tilt=tilt):
                bound(k, (8, 3), tail=0.066, tie=0.4, head=False, seed=s)
        if k.near:
            wood, iron, feather = Bunch(), Bunch(), Bunch()
            for a, y in ((1.0, 0.91), (3.95, 0.88)):
                c, q = math.cos(a), math.sin(a)
                shaft(wood, iron, feather, (c * 0.1, 0.13, q * 0.1), None, (c * 0.215, y, q * 0.215), (c, 0, q), (0, 1, 2), False)
            wood.give(k, "timber")
            feather.give(k, "paper")
    elif v == 1:
        k.basket(r=0.2, high=0.42, flare=1.12, ears=False, sides=10)
        for x, z, tilt, turn, s in ((-0.05, 0.03, 0.12, 1.9, 0.3), (0.06, -0.04, 0.1, -1.1, 1.0)):
            with k.at(x, 0.12, z, turn=turn, tilt=tilt):
                bound(k, (8, 3), head=False, seed=s)
    elif v == 2:
        for x, y, z, turn, tilt, s in ((-0.115, 0.064, -0.37, 0.05, math.pi / 2 - 0.036, 0.2), (0.1, 0.067, -0.35, -0.07, math.pi / 2 - 0.04, 0.9), (0.02, 0.196, 0.37, 0.2 + math.pi, math.pi / 2 - 0.0, 1.7)):
            with k.at(x, y, z, turn=turn, tilt=tilt):
                bound(k, (7, 2), seed=s)
    else:
        for x in (-0.3, 0.31):
            k.beam((x, 0, -0.07), (x + 0.008, 0.6, -0.075), 0.05, up=(0, 0, 1), taper=0.85)
            k.beam((x, 0.022, -0.16), (x, 0.02, 0.19), 0.055, 0.045)
        k.beam((-0.37, 0.53, -0.03), (0.38, 0.545, -0.03), 0.035, 0.06)
        k.board((-0.33, 0.052, 0.07), (0.34, 0.052, 0.075), 0.13, 0.022)
        for x in (-0.245, 0.03, 0.262):
            k.pole((x, 0.54, -0.03), (x + 0.004, 0.565, 0.075), 0.011, 0.009, "timber", 0, 4)
        for x, turn, tilt, s in ((-0.125, 0.04, -0.13, 0.5), (0.15, -0.05, -0.12, 1.3)):
            with k.at(x, 0.115, 0.082, turn=turn, tilt=tilt):
                bound(k, (7, 2), tie=0.4, nose=0.036, seed=s)
        if k.near:
            wood, iron, feather = Bunch(), Bunch(), Bunch()
            for x0, x1 in ((0.285, 0.245), (0.01, -0.012)):
                shaft(wood, iron, feather, (x0, 0.115, 0.1), None, (x1, 0.86, -0.004), (0.4, 0, 1), (0, 1, 2))
            wood.give(k, "timber")
            feather.give(k, "paper")
            iron.give(k, "iron")


@shape("brazier", 3, who="guards", breaks="coals", weight=34, hot=True, cover=0.3)
@lean
def brazier(k, v):
    r, high = ((0.27, 0.72), (0.34, 0.5), (0.22, 0.95))[v]
    for i in range(3):
        a = TAU * i / 3 + 0.2
        c, s = math.cos(a), math.sin(a)
        k.tube([(c * r * 1.15, 0, s * r * 1.15), (c * r * 0.72, high * 0.55, s * r * 0.72), (c * r * 1.02, high + 0.2, s * r * 1.02)], 0.014, 5, "iron")
    k.lathe([(0, high - 0.02), (r * 0.7, high - 0.02), (r * 0.72, high), (0, high)], 9, "iron")
    if k.near:
        for t in (0.05, 0.13, 0.21):
            a = TAU * np.arange(10) / 10
            q = r * (0.75 + 1.2 * t)
            k.tube(np.c_[np.cos(a) * q, 0 * a + high + t, np.sin(a) * q], 0.011, 4, "iron", True)
        for i in range(9):
            a = TAU * i / 9
            k.beam((math.cos(a) * r * 0.72, high - 0.01, math.sin(a) * r * 0.72), (math.cos(a) * r * 1.0, high + 0.22, math.sin(a) * r * 1.0), 0.016, 0.008, "iron")
    else:
        k.lathe([(r * 0.75, high), (r, high + 0.22)], 9, "iron")
    k.heap(r * 0.72, r * 0.72, 0.12, "ash", (0, high + 0.03, 0), 9, 2, 0.08, sink=0.035)


def cage(k, at, r=0.115, high=0.23, low=0.045, billets=6, turn=0.0):
    with k.at(*at, turn=turn):
        if not k.near:
            k.lathe([(low, 0), (r, high)], 7, "iron")
            k.lathe([(r * 0.7, high * 0.3), (r * 0.8, high + 0.17)], 5, "bark")
            return
        k.lathe([(low * 0.8, -0.05), (low, 0.012), (low * 1.12, 0.03)], 7, "iron")
        for i in range(6):
            a = TAU * i / 6 + k.w.uniform(-0.09, 0.09)
            c, q = math.cos(a), math.sin(a)
            top = high + k.w.uniform(0.012, 0.035)
            k.tube([(c * low * 0.9, 0.012, q * low * 0.9), (c * r * 0.8, high * 0.33, q * r * 0.8), (c * r * 1.05, top, q * r * 1.05)], 0.0085, 4, "iron")
        for y, s in ((high * 0.4, 0.86), (high * 0.92, 1.03)):
            a = TAU * np.arange(12) / 12
            k.tube(np.c_[np.cos(a) * r * s, y + 0.006 * np.sin(a * 2 + y * 9), np.sin(a) * r * s], 0.008, 4, "iron", True)
        for i in range(billets):
            a = i * 2.39996 + 0.5
            far = (0.0, 0.028, 0.045, 0.06, 0.04, 0.058, 0.05)[i]
            tip = 0.1 + 0.09 * k.w.random()
            p = np.array([-math.cos(a) * far * 0.7, 0.03 + 0.012 * i, -math.sin(a) * far * 0.7])
            b = np.array([math.cos(a) * (far + tip * 0.75), high + 0.09 + 0.1 * k.w.random(), math.sin(a) * (far + tip * 0.75)])
            n = 3 + i % 2
            k.pole(p, b, k.w.uniform(0.025, 0.033), k.w.uniform(0.02, 0.028), "bark", 0, n, rough=0.16)


@shape("torch", 2, stand="post", who="guards", breaks="splinters", weight=14, hot=True)
@lean
def torch(k, v):
    high = (1.88, 2.3)[v]
    t = np.linspace(0, 1, 6) if k.near else np.array([0, 1.0])
    lean_ = np.array([0.105, 0.045])
    x = lean_[0] * t + 0.062 * np.sin(t * 6.6 + 0.4) * np.sin(math.pi * t)
    z = lean_[1] * t + 0.045 * np.sin(t * 4.6 + 2.1) * np.sin(math.pi * t)
    y = -0.45 + (high + 0.45) * t
    k.tube(np.c_[x - 0.02, y, z], 0.055 - 0.02 * t ** 0.8, 7, "bark", rough=0.06)
    top = (x[-1] - 0.02, high, z[-1])
    if v == 0:
        cage(k, (top[0], high + 0.03, top[2]))
    else:
        k.beam((top[0], high - 0.1, top[2]), (top[0] + 0.42, high - 0.06, top[2] + 0.03), 0.04)
        k.beam((top[0], high - 0.4, top[2]), (top[0] + 0.28, high - 0.09, top[2] + 0.02), 0.03)
        k.tube([(top[0] + 0.36, high - 0.08, top[2]), (top[0] + 0.36, high - 0.22, top[2])], 0.008, 4, "iron")
        k.lathe([(0.05, 0), (0.06, 0.02), (0.055, 0.17), (0.02, 0.22), (0, 0.23)], 6, "iron", (top[0] + 0.36, high - 0.43, top[2]))
    for a, r, s, tip in ((0.4, 0.115, 0.17, 0.5), (2.35, 0.12, 0.2, 0.42), (4.5, 0.11, 0.15, 0.55)):
        with k.at(math.cos(a) * r, 0, math.sin(a) * r, turn=-a, roll=tip):
            k.hull(np.array([(-0.032, -0.06, -0.05), (-0.032, -0.06, 0.055), (0.036, -0.055, -0.045), (0.034, -0.05, 0.05), (-0.012, s * 0.62, -0.045), (0.0, s * 0.68, 0.04), (0.022, s * 0.5, -0.03), (0.026, s * 0.46, 0.035)]))


@shape("bracket", 1, stand="hang", who="guards", breaks="splinters", weight=9, hot=True)
@lean
def bracket(k, v):
    k.box((0, 0.165, 0.006), (0.06, 0.33, 0.014), "iron", soft=0.002)
    k.beam((0, 0.285, -0.05), (0.004, 0.3, 0.27), 0.026, 0.03, "iron")
    k.tube([(0, 0.05, -0.05), (0, 0.055, 0.03), (0.002, 0.11, 0.13), (0.003, 0.225, 0.2), (0.004, 0.29, 0.21)], 0.0115, 4, "iron")
    if k.near:
        for y in (0.022, 0.31):
            k.lathe([(0.011, 0), (0.008, 0.018), (0, 0.021)], 5, "iron", (0.002, y - 0.004, 0.012), (0, 0, 1))
    k.tube([(0.004, 0.265, 0.262), (0.004, 0.36, 0.262)], (0.017, 0.022), 6, "iron")
    cage(k, (0.004, 0.375, 0.262), turn=0.5)


@shape("banner", 3, stand="post", who="guards", breaks="cloth", weight=16)
@lean
def banner(k, v):
    high = (3.6, 4.4, 3.0)[v]
    k.pole((0, -0.5, 0), (0.02, high, 0), 0.036, 0.024, "timber", 0.006, 6)
    k.lathe([(0.02, 0), (0.035, 0.04), (0, 0.16)], 6, "iron", (0.02, high - 0.01, 0))
    if v < 2:
        w, h = ((0.72, 1.5), (0.6, 2.0))[v]
        k.beam((-0.06, high - 0.22, 0), (w + 0.08, high - 0.2, 0), 0.028)
        k.sheet(7, 9, lambda a, b: (0.05 + a * w * (1 - 0.06 * b), high - 0.24 - b * h - (0.16 * abs(a - 0.5) * 2 if b == 1 else 0) * -1, 0.05 * b * math.sin(a * 7 + b * 3 + v) + 0.02 * math.sin(a * 13)))
    else:
        k.sheet(9, 5, lambda a, b: (0.02 + a * 1.25, high - 0.12 - b * (0.6 - 0.34 * a) - 0.5 * a * a - 0.12 * a, 0.12 * a * math.sin(a * 8 + b)))


@shape("pavise", 2, stand="rest", who="archers", breaks="boards", weight=24, cover=1.2)
@lean
def pavise(k, v):
    high, w = ((1.3, 0.72), (1.45, 0.85))[v]
    with k.at(0, 0, 0.1, tilt=-0.2):
        for i in range(4 if k.near else 1):
            n = 4 if k.near else 1
            x = -w / 2 + w * (i + 0.5) / n
            k.board((x, 0, 0), (x, high * (1 - 0.04 * abs(i - 1.5)), 0), w / n * 0.97, 0.028, (0, 0, 1))
        for y in (0.28, high * 0.8):
            k.beam((-w / 2 + 0.03, y, -0.03), (w / 2 - 0.03, y, -0.03), 0.07, 0.035, up=(0, 0, 1))
        k.hull([(x, y, z) for x in (-0.05, 0.05) for y in (0.05, high) for z in (0.0,)] + [(0, 0.05, 0.07), (0, high * 1.02, 0.07)], "timber")
    k.pole((0.03, 0, -0.72), (0.0, high * 0.74, -0.09), 0.024, 0.022, "bark", 0, 5)


@shape("oilpot", 1, who="guards", breaks="hot oil", weight=170, hot=True, cover=0.6)
@lean
def oilpot(k, v):
    k.heap(0.4, 0.36, 0.1, "ash", (0, 0.02, 0), 9, 2, 0.2, sink=0.03)
    for i in range(4):
        a = TAU * i / 4 + 0.4
        k.stone((math.cos(a) * 0.36, 0.2, math.sin(a) * 0.36), (0.26, 0.4, 0.24), -a, 0.12)
    pot(k, (0, 0.36, 0), 0.38)
    for i in range(6 if k.near else 0):
        a = i * 1.05
        k.pole((math.cos(a) * 0.55, 0.05, math.sin(a) * 0.55), (0, 0.16, 0), 0.03, 0.026, "bark", 0, 5)
    k.pole((0.1, 0.72, 0.05), (0.5, 1.3, 0.2), 0.02, 0.016, "timber", 0, 5)


@shape("cheval", 2, who="guards", breaks="splinters", weight=90, cover=0.8)
@lean
def cheval(k, v):
    long = (2.3, 1.7)[v]
    k.pole((-long / 2, 0.58, 0), (long / 2, 0.6, 0.02), 0.1, 0.09, "bark", 0.006, 7, 2)
    n = (7, 5)[v]
    for i in range(n if not k.far else 3):
        n2 = n if not k.far else 3
        x = -long / 2 + 0.14 + (long - 0.28) * i / (n2 - 1)
        for e in (-1, 1) if i % 2 == 0 or not k.near else (-1 if i % 4 == 1 else 1,):
            y = 0 if i in (0, n2 - 1) or i % 2 == 0 else 0.12
            a, b = np.array([x + k.j(0.03), y, 0.52 * e]), np.array([x + k.j(0.05), 1.16 + k.j(0.05), -0.5 * e])
            k.pole(a, b, 0.036, 0.03, "bark", 0.004, 5)
            if k.near:
                k.lathe([(0.03, 0), (0, 0.13)], 5, "timber", b, b - a)


@shape("basketwork", 2, who="guards", breaks="wicker and earth", weight=420, cover=1.0)
@lean
def basketwork(k, v):
    for x, z, r, h in (((0, 0, 0.42, 1.02),), ((-0.44, 0, 0.4, 0.98), (0.42, 0.05, 0.43, 1.04)))[v]:
        rows = 9 if k.near else 1
        prof = [(r * 0.93, 0)]
        for i in range(rows):
            prof.append((r * (0.95 + 0.07 * math.sin(i / rows * 3)) + (0.014 if i % 2 else 0), h * (i + 1) / rows - 0.02))
        if k.near:
            prof += [(r * 0.9, h), (r * 0.88, h - 0.1), (0, h - 0.06)]
        k.lathe(prof, 12, "wicker", (x, 0, z), wobble=0.05)
        for i in range(8 if k.near else 0):
            a = TAU * i / 8 + x
            k.pole((x + math.cos(a) * r * 0.95, h - 0.2, z + math.sin(a) * r * 0.95), (x + math.cos(a) * r, h + 0.1 + k.j(0.04), z + math.sin(a) * r), 0.016, 0.012, "bark", 0, 4)


@shape("cover", 1, who="the watch", breaks="billets and tarred cloth", weight=640, cover=0.9, cloth=True)
@lean
def cover(k, v):
    side = np.array([(-0.63, 0.03), (-0.55, 0.24), (-0.5, 0.52), (-0.45, 0.76), (-0.22, 0.88), (0.06, 0.92), (0.3, 0.86), (0.47, 0.7), (0.52, 0.42), (0.58, 0.2), (0.7, 0.03)])
    at = np.linspace(0, 1, len(side))

    def lie(a, b):
        z, y = np.interp(b, at, side[:, 0]), np.interp(b, at, side[:, 1])
        fold = 0.03 * math.sin(a * 17 + b * 3) * (1 - min(1.0, y / 0.7)) + 0.018 * math.sin(a * 7 + 1)
        return -0.92 + 1.84 * a + 0.05 * math.sin(b * 9), max(0.015, y * (1 - 0.07 * math.sin(a * 5 + 0.6)) - 0.05 * (a > 0.96)), z * (1 + 0.04 * math.sin(a * 11)) + fold

    k.sheet(12, 11, lie, 0.014)
    if k.far:
        k.box((0, 0.36, 0), (1.95, 0.7, 0.8), "bark", soft=0.0)
        return
    y, row = 0.1, 0
    while y < 0.78:
        n = 6 if row < 3 else 5 if row < 5 else 3
        for i in range(n if k.near else 2):
            z = -0.38 + 0.76 * (i + 0.5) / (n if k.near else 2)
            k.split((k.j(0.07), y, z + k.j(0.01)), 0.068 if k.near else 0.13, 2.02 + k.j(0.1), math.pi / 2)
        y += 0.128 if k.near else 0.27
        row += 1 if k.near else 2
    for x, z, s in ((-0.7, -0.66, 0.24), (0.05, -0.68, 0.2), (0.74, -0.65, 0.26), (-0.4, 0.73, 0.22), (0.5, 0.74, 0.25)):
        k.rock((x, 0.07, z), (s, 0.17, s * 0.8), points=10)
    if k.near:
        for a in (0.27, 0.71):
            k.tube([np.array(lie(a, b)) + (0, 0.02, 0) for b in np.linspace(0.04, 0.97, 9)], 0.011, 4, "rope")


@shape("horn", 1, who="the watch", breaks="nothing", weight=1)
@lean
def horn(k, v):
    t = np.linspace(0, 1, k.n(9, 5, 3))
    a = 0.25 + 1.75 * t
    p = np.c_[0.27 * np.cos(a), 0.045 + 0.012 * t, 0.27 * np.sin(a) - 0.17]
    k.tube(p, 0.044 - 0.032 * t ** 0.85, 9, "bone")
    if k.far:
        return
    d = p[0] - p[1]
    k.tube([p[0] - d * 0.05, p[0] + d / np.linalg.norm(d) * 0.012], 0.049, 9, "iron")
    if k.near:
        q = np.linspace(0, 1, 9)
        k.tube(np.c_[p[1][0] + (p[-2][0] - p[1][0]) * q, 0.008 + 0.03 * (np.abs(2 * q - 1) ** 6), -0.06 - 0.13 * np.sin(math.pi * q) + 0.02 * np.sin(q * 11) + p[1][2] * (1 - q) + p[-2][2] * q], 0.006, 4, "leather")


@shape("hides", 1, who="guards", breaks="hides", weight=60)
@lean
def hides(k, v):
    high, long = 0.9, 1.72
    for x in (-long / 2 + 0.06, long / 2 - 0.07):
        for e in (-1, 1):
            k.pole((x + 0.02 * e, 0, e * 0.33), (x - 0.01 * e, high + 0.075, -e * 0.055), 0.03, 0.025, "bark", 0.006, 5)
    k.pole((-long / 2 - 0.09, high, 0.0), (long / 2 + 0.1, high + 0.012, 0.005), 0.034, 0.028, "bark", 0.004, 6)
    k.pole((-long / 2 + 0.05, 0.3, 0.215), (long / 2 - 0.05, 0.315, -0.2), 0.021, 0.018, "bark", 0, 5)
    skins = ((-0.72, 0.6, 0.62, 0.5, 0, 0.0), (0.14, 0.58, 0.55, 0.66, 0, 1.3), (-0.3, 0.68, 0.7, 0.58, 1, 2.1), (0.26, 0.42, 0.3, 0.6, 2, 3.4), (-0.7, 0.44, 0.42, 0.34, 2, 4.7))
    fold = lambda x: 0.026 * math.sin(x * 10.5 + 0.7) + 0.007 * math.sin(x * 15 + 2)
    for x0, wide, front, back, layer, s in skins:
        nu, nv = 7, 9

        def lie(a, b):
            e = 2 * b - 1
            shank = 0.13 * abs(2 * a - 1) ** 2.2 - 0.075 * math.sin(math.pi * a) ** 2 + 0.045 * math.sin(a * 7 + s)
            drop = (front if e > 0 else back) * (1 + (shank if e > 0 else -0.6 * shank + 0.05 * math.sin(a * 5 + s)) * 1.5)
            pull = 1 - 0.2 * math.sin(math.pi * min(1, abs(e) * 1.25)) + 0.1 * max(0, abs(e) - 0.8) * 5
            x = x0 + wide * (0.5 + (a - 0.5) * pull) + 0.03 * e * math.sin(s)
            q = abs(e)
            deep = 0.045 * min(1, q * 4) + (drop - 0.045) * max(0, q - 0.25) / 0.75
            out = 0.049 + 0.029 * layer + 0.075 * deep
            z = math.copysign(1, e) * (out + fold(x) * min(1, deep * 1.8)) if q > 1e-6 else 0.0
            return x, max(0.02, high + 0.047 + 0.026 * layer - deep), z

        k.sheet(nu, nv, lie, 0.013, "leather")
