import math
import numpy as np
from kit import *
from timber import Bed, Bunch, Manifold, lean


def dressed(k, at, size, turn=0.0, tilt=0.0, roll=0.0, broken=None, boss=0.036, cut=0.13):
    a, b, c = np.asarray(size, float) / 2
    with k.at(*at, turn=turn, tilt=tilt, roll=roll):
        if not k.near:
            k.stone((0, 0, 0), size, soft=0.03)
            return
        e = k.w.uniform(-0.005, 0.005, (8, 3))
        out = np.array([(x * a, y * b, z * c) for z in (1, -1) for x, y in ((-1, -1), (1, -1), (1, 1), (-1, 1))]) + e
        rim = k.w.uniform(0.032, 0.046)
        u, v = np.array([0, 0.09, 0.3, 0.52, 0.73, 0.92, 1]), np.array([0, 0.14, 0.5, 0.86, 1])
        n, m = len(u), len(v)
        grid = []
        for j in range(m):
            for i in range(n):
                edge = i in (0, n - 1) or j in (0, m - 1)
                x, y = (2 * u[i] - 1) * (a - rim), (2 * v[j] - 1) * (b - rim)
                if edge:
                    grid.append((x, y, c))
                else:
                    grid.append((x + k.w.uniform(-0.016, 0.016), y + k.w.uniform(-0.012, 0.012), c + boss * k.w.uniform(0.45, 1.3)))
        p = np.r_[out, np.array(grid)]
        f = []
        at_ = lambda i, j: 8 + j * n + i
        for j in range(m - 1):
            for i in range(n - 1):
                q = at_(i, j), at_(i + 1, j), at_(i + 1, j + 1), at_(i, j + 1)
                f += [(q[0], q[1], q[2]), (q[0], q[2], q[3])] if (i + j) % 2 else [(q[0], q[1], q[3]), (q[1], q[2], q[3])]
        sides = ([at_(i, 0) for i in range(n)], [at_(n - 1, j) for j in range(m)], [at_(i, m - 1) for i in reversed(range(n))], [at_(0, j) for j in reversed(range(m))])
        for h, line in enumerate(sides):
            f += [(h, w, q) for q, w in zip(line, line[1:])] + [(h, (h + 1) % 4, line[-1])]
        f += [(4, 6, 5), (4, 7, 6), (0, 4, 5), (0, 5, 1), (1, 5, 6), (1, 6, 2), (2, 6, 7), (2, 7, 3), (3, 7, 4), (3, 4, 0)]
        q = Bunch()
        q.add(p, f)
        body = Manifold(Mesh64(q.p[0], q.f[0].astype(np.uint64)))
        assert body.status() == m3.Error.NoError and body.volume() > 0
        for x, y, z in (broken or ()):
            i = np.arange(9) + 0.5
            t, w = np.arccos(1 - 2 * i / 9), i * 2.39996 + k.w.uniform(0, 6)
            g = np.c_[np.sin(t) * np.cos(w), np.cos(t), np.sin(t) * np.sin(w)] * k.w.uniform(0.8, 1.15, (9, 1)) * (cut, cut * 0.8, cut * 0.95)
            body = body - Manifold.hull_points((g + (x * a, y * b, z * c)).astype(np.float32))
        k.solid(body, "stone")


@shape("ashlar", 4, who="masons", breaks="chips", weight=300)
@lean
def ashlar(k, v):
    a, b, c = ((0.78, 0.37, 0.48), (0.95, 0.34, 0.42), (0.6, 0.43, 0.5), (0.52, 0.3, 0.38))[v]
    if v == 2:
        dressed(k, (0.02, 0.035 + b / 2, 0), (a, b, c), 0.05, 0.0, -0.085, ((1, 1, 1),), 0.04, 0.12)
        k.beam((-0.2, 0.038, -0.36), (-0.23, 0.036, 0.35), 0.085, 0.07)
        k.stone((0.25, 0.015, 0.2), (0.16, 0.05, 0.12), 0.5, 0.2)
    else:
        dressed(k, (0, 0.072 + b / 2, 0), (a, b, c), 0.03, 0.0, 0.012, ((-1, 1, 1),), 0.036, 0.14)
        for x, r in ((-a * 0.31, 0.04), (a * 0.28, 0.037)):
            k.pole((x, r, -c * 0.68), (x + 0.03, r, c * 0.72), r, r * 0.9, "bark", 0, 5)
    if v == 1:
        dressed(k, (0.1, 0.55, 0.03), (0.56, 0.27, 0.4), 0.22)


@shape("ashlars", 3, who="masons", breaks="chips", weight=1900, cover=1.0)
@lean
def ashlars(k, v):
    plan = (
        ((-0.62, 0, 0, 0.7, 0.36, 0.5), (0.12, 0, 0.03, 0.72, 0.36, 0.46), (0.86, 0, -0.02, 0.66, 0.33, 0.5), (-0.3, 0.4, 0.02, 0.74, 0.32, 0.48), (0.5, 0.4, 0.0, 0.62, 0.34, 0.42), (0.05, 0.78, 0.04, 0.6, 0.27, 0.44)),
        ((-0.36, 0, -0.3, 0.68, 0.38, 0.5), (0.4, 0, -0.27, 0.74, 0.38, 0.52), (-0.32, 0, 0.32, 0.72, 0.34, 0.54), (0.45, 0, 0.34, 0.6, 0.38, 0.5), (0.0, 0.42, -0.06, 0.78, 0.34, 0.56)),
        ((-0.95, 0, 0.0, 0.62, 0.3, 0.44), (-0.22, 0, 0.06, 0.7, 0.34, 0.42), (0.5, 0, -0.03, 0.6, 0.3, 0.46), (1.2, 0, 0.1, 0.66, 0.36, 0.42), (-0.55, 0.36, 0.0, 0.7, 0.3, 0.42), (0.9, 0.38, 0.03, 0.58, 0.3, 0.42)),
    )[v]
    for x, y, z, a, b, c in plan:
        dressed(k, (x, y + b / 2 + (0.07 if y == 0 else 0.034), z), (a, b, c), k.j(0.06) + (math.pi if v == 1 and z < -0.2 else 0), 0, 0, ((1 if x > 0 else -1, 1, 1),) if y > 0.3 and x > 0 else None, 0.03, 0.11)
    xs = [q[0] for q in plan]
    for z in (-0.17, 0.18):
        for d in (0,) if v != 1 else (-0.3, 0.3):
            k.pole((min(xs) - 0.4, 0.04, z + d), (max(xs) + 0.4, 0.04, z + d + 0.02), 0.042, 0.038, "bark", 0, 5)


@shape("rubble", 5, who="masons", breaks="nothing", weight=1600, cover=0.7)
@lean
def rubble(k, v):
    rx_, rz_, high, n = ((1.25, 0.95, 0.62, 34), (0.85, 0.75, 0.42, 26), (1.7, 1.0, 0.75, 44), (0.6, 0.45, 0.26, 16), (1.9, 0.7, 0.4, 36))[v]
    k.heap(rx_ * 0.98, rz_ * 0.98, high * 0.84, "earth", (0, 0, 0), 13, 4, 0.25, 1.5)
    for i in range(n if k.near else n // 4 if k.mid else 3):
        n2 = n if k.near else n // 4 if k.mid else 3
        a, q = i * 2.39996 + k.j(0.3), ((i + 0.5) / n2) ** 0.6 * 1.06
        x, z = math.cos(a) * q * rx_, math.sin(a) * q * rz_
        y = high * 0.84 * max(0, 1 - q ** 1.5)
        g = (0.2 + 0.2 * k.w.random() ** 2 + (0.08 if q > 0.75 else 0)) * (1 if k.near else 1.7)
        if i % 4 == 0:
            k.stone((x, y + g * 0.2, z), (g * 1.5, g * 0.85, g), a * 1.7, 0.16, tilt=k.j(0.5), roll=k.j(0.5))
        else:
            k.rock((x, y + g * 0.16, z), (g * 1.25, g * 0.85, g), turn=a, points=9)


@shape("sand", 2, who="masons", breaks="nothing", weight=1500, cover=0.4)
@lean
def sand(k, v):
    k.heap((1.15, 0.8)[v], (0.95, 0.72)[v], (0.6, 0.42)[v], "sand", (0, 0, 0), 17, 5, 0.12, 1.35, lean=(0.15, -0.08))
    if v == 0:
        spade(k, (0.3, 0.38, 0.2), 0.35, 0.5)


def spade(k, at, lean=0.0, turn=0.0, long=1.15, kind="spade"):
    with k.at(*at, turn=turn, tilt=lean):
        k.pole((0, 0.05, 0), (0, long, 0), 0.018, 0.016, "timber", 0.008, 5)
        if kind == "spade":
            k.hull([(-0.09, 0.08, -0.008), (0.09, 0.08, -0.008), (-0.09, 0.08, 0.012), (0.09, 0.08, 0.012), (-0.08, -0.2, -0.006), (0.08, -0.2, -0.006), (0, -0.25, 0.0), (0, -0.25, 0.008)], "iron")
            k.beam((-0.06, long, 0), (0.06, long, 0), 0.028)
        elif kind == "fork":
            k.beam((-0.11, 0.05, 0), (0.11, 0.05, 0), 0.022, stuff="iron")
            for x in (-0.1, 0.0, 0.1):
                k.beam((x, 0.05, 0), (x * 1.05, -0.28, 0.03), 0.014, stuff="iron", taper=0.5)
        elif kind == "rake":
            k.beam((-0.26, 0.03, 0), (0.26, 0.03, 0), 0.04)
            for i in range(6 if k.near else 0):
                k.beam((-0.22 + i * 0.088, 0.02, 0), (-0.22 + i * 0.088, -0.02, 0.09), 0.014)
        elif kind == "maul":
            k.lathe([(0.075, -0.13), (0.085, 0), (0.075, 0.13)], 8, "timber", (0, 0.05, 0), (1, 0, 0))
        elif kind == "broom":
            k.lathe([(0.015, 0.1), (0.05, 0.05), (0.11, -0.32), (0, -0.34)], 7, "wicker")


@shape("tools", 4, stand="lean", who="labourers", breaks="nothing", weight=8)
@lean
def tools(k, v):
    sets = (("spade", "fork"), ("rake", "spade", "maul"), ("fork", "broom"), ("spade",))[v]
    for i, q in enumerate(sets):
        low = {"spade": 0.25, "fork": 0.29, "rake": 0.03, "maul": 0.04, "broom": 0.34}[q]
        spade(k, ((i - (len(sets) - 1) / 2) * 0.24, low, 0.0), 0.0, 0.1 * (i - 1), (1.2, 1.35, 1.1)[i % 3], q)


@shape("lime", 2, who="masons", breaks="boards", weight=700, cover=0.3)
@lean
def lime(k, v):
    x, z = ((1.9, 1.3), (1.1, 0.8))[v]
    for e in (-1, 1):
        k.beam((-x / 2 - 0.1, 0.13, e * z / 2), (x / 2 + 0.12, 0.13, e * z / 2), 0.05, 0.28)
        k.beam((e * x / 2, 0.12, -z / 2), (e * x / 2, 0.12, z / 2), 0.05, 0.26)
        for q in (-1, 1):
            k.pole((e * x * 0.3, -0.1, q * (z / 2 + 0.05)), (e * x * 0.3, 0.36, q * (z / 2 + 0.05)), 0.028, 0.025, "bark", 0, 5)
    k.heap(x * 0.46, z * 0.45, 0.16, "lime", (0, 0.03, 0), 12, 2, 0.05, sink=0.05, flat=0.35)
    if v == 0:
        k.pole((0.3, 0.12, 0.1), (1.0, 0.72, 0.95), 0.018, 0.016, "timber", 0, 5)
        k.bucket((-1.25, 0, 0.3), fill="water")
    else:
        k.pole((0.1, 0.12, 0.1), (0.75, 0.5, 0.7), 0.018, 0.016, "timber", 0, 5)


@shape("banker", 2, who="masons", breaks="chips", weight=380, cover=0.8)
@lean
def banker(k, v):
    if v == 0:
        for x in (-0.26, 0.27):
            k.stone((x, 0.2, 0), (0.42, 0.42, 0.6), k.j(0.1), 0.1)
        k.board((-0.5, 0.45, 0), (0.52, 0.45, 0.02), 0.6, 0.06)
        k.stone((0.02, 0.65, 0), (0.62, 0.34, 0.42), 0.08, 0.1)
    else:
        k.pole((0, 0, 0), (0, 0.6, 0), 0.32, 0.3, "bark", 0, 10)
        with k.at(0, 0.6, 0, turn=0.3):
            k.prism([(-0.26, 0), (0.26, 0), (0.24, 0.16), (0.12, 0.3), (-0.12, 0.3), (-0.24, 0.16)], -0.19, 0.19, "stone")
    if k.near:
        k.lathe([(0.055, 0), (0.07, 0.12), (0, 0.13)], 8, "timber", (0.36 if v == 0 else 0.42, 0.485 if v == 0 else 0.0, 0.2))
        k.beam((-0.38, 0.5 if v == 0 else 0.02, 0.2), (-0.2 if v == 0 else -0.45, 0.5 if v == 0 else 0.02, 0.24 if v == 0 else 0.4), 0.02, stuff="iron")
        for i in range(14):
            a = i * 2.4
            q = 0.5 + 0.35 * ((i * 0.618) % 1)
            k.rock((math.cos(a) * q, 0.015, math.sin(a) * q), (0.1, 0.05, 0.08), points=7)


@shape("grindstone", 1, who="smiths", breaks="boards", weight=95, cover=0.7)
@lean
def grindstone(k, v):
    k.lathe([(0.0, -0.05), (0.33, -0.05), (0.34, 0), (0.33, 0.05), (0, 0.05)], 16, "stone", (0, 0.72, 0), (1, 0, 0))
    for e in (-1, 1):
        k.beam((e * 0.15, 0.74, -0.55), (e * 0.15, 0.74, 0.55), 0.06, 0.08)
        for z in (-0.48, 0.48):
            k.beam((e * 0.24, 0, z * 1.1), (e * 0.15, 0.76, z), 0.06, up=(0, 0, 1))
    for z in (-0.5, 0.5):
        k.beam((-0.18, 0.4, z * 1.03), (0.18, 0.4, z * 1.03), 0.04, 0.06)
    k.pole((-0.2, 0.74, 0), (0.32, 0.74, 0), 0.02, 0.02, "iron", 0, 6)
    k.beam((0.32, 0.76, 0), (0.32, 0.5, 0.05), 0.026, stuff="iron")
    k.pole((0.31, 0.52, 0.05), (0.45, 0.52, 0.05), 0.02, 0.02, "timber", 0, 5)
    k.beam((-0.13, 0.36, 0), (0.13, 0.36, 0), 0.26, 0.05)


@shape("anvil", 2, who="smiths", breaks="nothing", weight=140, cover=0.4)
@lean
def anvil(k, v):
    k.lathe([(0.29, 0), (0.26, 0.1), (0.25, 0.48)], 11, "bark", wobble=0.06)
    k.hoop(0.25, 0.4, 0.04, 0.008, 11)
    k.hull([(x, 0.48, z) for x in (-0.13, 0.13) for z in (-0.09, 0.09)] + [(x, 0.56, z) for x in (-0.08, 0.08) for z in (-0.05, 0.05)], "iron")
    k.hull([(x, 0.6, z) for x in (-0.12, 0.13) for z in (-0.05, 0.05)] + [(x, 0.72, z) for x in (-0.2, 0.17) for z in (-0.06, 0.06)], "iron")
    k.box((0, 0.58, 0), (0.17, 0.08, 0.1), "iron", soft=0.001)
    k.hull([(0.13, 0.62, -0.04), (0.13, 0.62, 0.04), (0.16, 0.715, -0.05), (0.16, 0.715, 0.05), (0.38, 0.71, 0)], "iron")
    if v:
        k.pole((-0.02, 0.735, 0.03), (0.02, 0.75, 0.36), 0.015, 0.014, "timber", 0, 5)
        k.box((-0.03, 0.76, 0.0), (0.12, 0.06, 0.055), "iron", 0.1, 0.002)
        k.bucket((0.52, 0, 0.2), 0.16, 0.3, "water")


@shape("rope", 3, who="builders", breaks="nothing", weight=12)
@lean
def rope(k, v):
    k.coil(r=(0.23, 0.29, 0.18)[v], turns=(3, 4, 2)[v], thick=(0.0135, 0.0145, 0.013)[v])


@shape("ropehung", 1, stand="hang", who="labourers", breaks="nothing", weight=8)
@lean
def ropehung(k, v):
    top, thick = 0.562, 0.0145
    k.pole((0, top - 0.05, -0.05), (0.008, top - 0.022, 0.215), 0.022, 0.02, "timber", 0, 6)
    k.box((0.0, top - 0.04, 0.012), (0.12, 0.19, 0.024))
    if not k.near:
        k.box((0, top / 2, 0.09), (0.26, top * 0.97, 0.1), "rope")
        return
    n, turns = 11, 4
    w = np.arange(n * turns + 1) / n
    a = TAU * w
    drop = np.interp(w, [0, 0.5, 1.5, 2.5, 3.5, 4], [0.5, 0.56, 0.5, 0.575, 0.53, 0.5])
    wide = np.interp(w, [0, 1, 2, 3, 4], [0.1, 0.125, 0.108, 0.132, 0.115])
    h = (1 - np.cos(a)) / 2
    x = wide * np.sin(a) * (0.42 + 0.58 * h ** 0.8) + 0.012 * np.sin(a * 0.5 + 1)
    y = top + 0.012 - drop * h
    z = 0.048 + 0.032 * w + 0.004 * h * np.sin(a * 0.5 + 0.4)
    line = np.c_[x, y, z]
    t = np.linspace(0, 1, 7)[1:]
    tail = np.c_[0.03 + 0.05 * np.sin(t * 3.4), top + 0.012 - 0.42 * t ** 1.15, 0.048 + 0.032 * turns + 0.03 * np.sin(np.minimum(1, t * 1.6) * 2.2)]
    k.cord(np.r_[line, tail], thick * 0.95)


@shape("dung", 3, who="grooms", breaks="nothing", weight=2400, cover=0.5)
@lean
def dung(k, v):
    a, b, c = ((1.5, 1.15, 0.95), (1.0, 0.85, 0.6), (2.1, 1.3, 0.85))[v]
    k.heap(a, b, c, "earth", (0, 0, 0), 16, 5, 0.2, 2.6, lean=(0.1, 0.06))
    k.strew(64, 0.34)
    if v == 0:
        spade(k, (0.4, c * 0.82, 0.1), 0.3, 0.8, 1.2, "fork")


@shape("hay", 4, who="horses", breaks="nothing", weight=400, cover=0.8)
@lean
def hay(k, v):
    a, b, c = ((1.35, 1.2, 1.25), (0.85, 0.75, 0.62), (1.9, 1.1, 1.0), (0.55, 0.5, 0.32))[v]
    k.heap(a, b, c, "straw", (0, 0, 0), 17, 6, 0.18, 2.3)
    k.strew((54, 40, 54, 30)[v], 0.5)
    if v == 0:
        spade(k, (0.55, 0.75, 0.55), 0.5, 0.8, 1.35, "fork")


def wisp(q, at, turn, long, wide, high, bend=0.0, lift=0.0):
    c, s = math.cos(turn), math.sin(turn)
    along = np.array([-0.5, -0.17, 0.2, 0.5]) * long
    side = bend * long * (1 - (2 * along / long) ** 2)
    up = lift * (along / long + 0.5) ** 2
    w = np.array([0, 1.0, 0.85, 0]) * wide / 2
    base = np.c_[at[0] + along * c - side * s, up, at[1] + along * s + side * c]
    n = np.array([-s, 0, c])
    p = [base[0] + (0, high * 0.25, 0)]
    for i in (1, 2):
        p += [base[i] - n * w[i], base[i] + n * w[i], base[i] + (0, high * (1.0 if i == 1 else 0.8), 0) + n * w[i] * 0.2]
    p.append(base[3] + (0, high * 0.2, 0))
    q.add(p, [(0, 1, 2), (0, 2, 3), (0, 3, 1), (1, 4, 5), (1, 5, 2), (2, 5, 6), (2, 6, 3), (3, 6, 4), (3, 4, 1), (7, 5, 4), (7, 6, 5), (7, 4, 6)])


def stalk(q, at, turn, long, lift, thick=0.006):
    d, n = np.array([math.cos(turn), 0, math.sin(turn)]) * long / 2, np.array([-math.sin(turn), 0, math.cos(turn)]) * thick
    c = np.array([at[0], 0, at[1]])
    q.tetra(c - d - n, c - d + n, c + d + (0, lift, 0), c + d + (0, lift + thick * 1.5, 0))


@shape("straw", 3, who="beasts", breaks="nothing", weight=20)
@lean
def straw(k, v):
    a, b = ((1.08, 0.82), (0.7, 0.62), (1.6, 0.9))[v]
    many, thin = ((13, 24), (10, 18), (18, 28))[v]
    q = Bunch()
    for i in range(many):
        t = (i + 0.5) / many
        r, h = 0.72 * t ** 0.75, i * 2.39996 + k.w.uniform(-0.5, 0.5)
        wisp(q, (math.cos(h) * r * a, math.sin(h) * r * b), h * 1.9 + k.w.uniform(-0.6, 0.6), k.w.uniform(0.36, 0.6) * (1.1 - 0.35 * t), k.w.uniform(0.024, 0.044) * (1.15 - 0.45 * t), k.w.uniform(0.016, 0.03), k.w.uniform(-0.16, 0.16), k.w.uniform(0, 0.016))
    q.give(k, "straw")
    q = Bunch()
    for i in range(many):
        t = (i + 0.5) / many
        r, h = 0.72 * t ** 0.75, i * 2.39996
        for e in (1 - 2 * (i % 2),):
            stalk(q, (math.cos(h) * r * a + e * 0.05, math.sin(h) * r * b - e * 0.03), h * 1.9 + e * k.w.uniform(0.1, 0.5), k.w.uniform(0.3, 0.5), k.w.uniform(0.0, 0.03), 0.008)
    for i in range(thin):
        t = (i + 0.5) / thin
        r, h = 0.3 + 0.66 * t ** 0.9, i * 2.39996 + 1 + k.w.uniform(-0.4, 0.4)
        stalk(q, (math.cos(h) * r * a, math.sin(h) * r * b), k.w.uniform(0, TAU), k.w.uniform(0.18, 0.42), k.w.uniform(0.0, 0.035))
    q.give(k, "straw")


@shape("sheaf", 3, who="horses", breaks="nothing", weight=9)
@lean
def sheaf(k, v):
    def one(at, tilt, turn, r=0.17):
        with k.at(*at, turn=turn, tilt=tilt):
            n = k.n(12, 5, 5)
            e = TAU * (np.arange(n) + k.w.uniform(-0.2, 0.2, n)) / n
            deep = np.where(np.arange(n) % 2, 0.86, 1.1) if k.near else np.ones(n)
            rows = []
            for q, y, rough in ((0.9, 0.0, 0.035), (0.86, 0.16, 0), (0.66, 0.42, 0), (0.86, 0.6, 0), (1.12, 0.84, 0.03), (0.72, 1.0, 0.05))[:: k.n(1, 2, 5)]:
                m = r * q * (1 + (deep - 1) * (0.5 if y == 0.42 else 1.0)) * k.w.uniform(0.95, 1.05, n)
                rows.append(np.c_[np.cos(e) * m, y + (k.w.uniform(-rough, rough, n) if k.near else 0 * e), np.sin(e) * m])
            k.rings(rows, "straw")
            k.hoop(r * 0.71, 0.42, 0.035, 0.012, 9, "rope")
            p, f = [], []
            for i in range(17 if k.near else 0):
                h, ears = k.w.uniform(0, TAU), i % 3 != 0
                q = r * (k.w.uniform(0.35, 1.0) if ears else k.w.uniform(0.6, 0.95))
                out = np.array([math.cos(h), 0, math.sin(h)])
                side = np.array([-math.sin(h), 0, math.cos(h)]) * 0.008
                a_ = out * q + (0, 0.88 if ears else 0.14, 0)
                b_ = out * (q + k.w.uniform(0.02, 0.1)) + side * k.w.uniform(-6, 6) + (0, k.w.uniform(1.03, 1.17) if ears else k.w.uniform(-0.03, 0.0), 0)
                t = [a_ - side, a_ + side, a_ + out * 0.012, b_]
                if np.dot(np.cross(t[1] - t[0], t[2] - t[0]), t[3] - t[0]) < 0:
                    t[0], t[1] = t[1], t[0]
                f.append(np.array([(0, 2, 1), (0, 1, 3), (1, 2, 3), (2, 0, 3)]) + 4 * len(p))
                p.append(np.array(t))
            if p:
                k.mesh(np.concatenate(p), np.concatenate(f), "straw")
    if v == 0:
        for i in range(5):
            a = TAU * i / 5
            one((math.cos(a) * 0.3, 0, math.sin(a) * 0.3), -0.2, math.pi / 2 - a, 0.15)
    elif v == 1:
        for x, y, z in ((-0.3, 0.16, 0), (0.02, 0.16, 0.05), (0.34, 0.16, -0.02), (-0.14, 0.42, 0.02), (0.19, 0.42, 0)):
            one((x, y, z - 0.5), math.pi / 2, k.j(0.1), 0.17)
    else:
        one((0, 0.16, -0.5), math.pi / 2, 0.1)


@shape("chips", 2, who="carpenters", breaks="nothing", weight=8)
@lean
def chips(k, v):
    bed, q = Bed(1.0, 0.01), Bunch()
    kinds = [2] * 15 + [3] * 4 + [1] * 20 + [0] * 22
    for i, kind in enumerate(kinds):
        t = (i + 0.5) / len(kinds)
        for go in range(40):
            r = (k.w.random() ** 0.75 * (0.25 + 0.75 * t) + 0.012 * go) * (0.8 if kind else 0.88)
            h = k.w.uniform(0, TAU)
            x, z = -0.06 + math.cos(h) * r * 1.1, -0.04 + math.sin(h) * r * 0.88
            R = ry(k.w.uniform(0, TAU))
            long = k.w.uniform(*((0.03, 0.05), (0.06, 0.09), (0.1, 0.15), (0.09, 0.12))[kind])
            wide, high = long * k.w.uniform(0.4, 0.7), k.w.uniform(0.007, 0.012) * (1 + kind * 0.45)
            e = k.w.uniform(-0.16, 0.16, 8)
            if kind == 3:
                p = np.array([(x_ * long * 0.24, y_, z_) for x_ in (-1, 1) for y_, z_ in ((0, -0.058), (0, 0.022), (0.043, -0.01), (0.043, 0.02))])
            else:
                p = [(-0.5 + e[0], 0, -0.5 + e[1]), (0.5 + e[2], 0, -0.45 + e[3]), (0.5 + e[4], 0, 0.45 + e[5]), (-0.45 + e[6], 0, 0.5 + e[7])]
                p += [(-0.32 + e[1], 1, 0.3 + e[0]), (0.34 + e[3], 0.7 + e[2], 0.34 + e[4])] if kind == 2 else [(0.3 * e[1], 1, 0.25 + e[0])]
                p = np.array(p) * (long, high, wide)
                if kind and i % 4 == 1:
                    p = p @ rz(0.22 + 0.5 * abs(e[0])).T
                    p[:, 1] -= p[:, 1].min()
            p = p @ R.T + (x, 0, z)
            m, n, low, top, ok = bed.lie(p)
            if ok.any() and not (bed.high[m, n][ok] > 0).any():
                break
        else:
            continue
        bed.put(p)
        if kind < 3:
            q.hull(p)
        else:
            path = np.array([(-0.055, 0.0015), (-0.012, 0.0015), (0.022, 0.012), (0.017, 0.038), (-0.008, 0.042), (-0.016, 0.022)]) * (1, 1 + e[0])
            t2 = np.gradient(path, axis=0)
            t2 = t2 / np.linalg.norm(t2, axis=1)[:, None]
            rows = []
            for (a, b), d in zip(path, t2):
                rows += [(-long * 0.22, b, a), (long * 0.22, b, a + 0.006 * e[1]), (0, b + 0.0035 * d[0], a - 0.0035 * d[1])]
            rows = np.array(rows)
            rows[:, 1] += 0.0004 - min(0, rows[:, 1].min())
            f = [(0, 2, 1), (15, 16, 17)]
            for j in range(5):
                for a in range(3):
                    b = (a + 1) % 3
                    f += [(3 * j + a, 3 * j + b, 3 * j + 3 + b), (3 * j + a, 3 * j + 3 + b, 3 * j + 3 + a)]
            q.add(rows @ R.T + (x, 0, z), f)
    q.give(k, "timber")
