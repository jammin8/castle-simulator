import math
import numpy as np
from kit import *


@shape("barrel", 4, who="cooks, guards", breaks="staves and hoops", weight=160)
def barrel(k, v):
    r, high = ((0.29, 0.84), (0.37, 1.04), (0.33, 0.9), (0.25, 0.66))[v]
    k.barrel(r=r, high=high, lid=v != 2, fill="water" if v == 2 else None, turn=v * 0.7, hoops=4, sides=(15, 15, 15, 13)[v])
    if v == 0 and k.near:
        with k.at(0, high * 0.53, 0, turn=0.5):
            k.lathe([(0.034, r * 0.9), (0.03, r + 0.02), (0.0, r + 0.022)], 5, "timber", (0, 0, 0), (0, 0, 1))
    if v == 1 and k.near:
        k.board((-0.25, high - 0.028, 0.03), (0.255, high - 0.026, -0.05), 0.11, 0.024)
        k.lathe([(0.03, 0), (0.024, 0.075)], 5, "timber", (0.1, high - 0.06, 0.12))
    if v == 2:
        k.board((-0.36, high + 0.016, 0.0), (0.37, high + 0.022, -0.13), 0.19, 0.026)
        if k.near:
            k.board((-0.33, high + 0.018, 0.16), (0.34, high + 0.018, 0.1), 0.13, 0.022)


def chock(k, x, y, z, e, high=0.13):
    k.hull([(x, y, z - 0.045), (x, y, z + 0.05), (x + e * 0.16, y, z - 0.05), (x + e * 0.16, y, z + 0.045), (x + e * 0.15, y + high, z - 0.035), (x + e * 0.14, y + high * 0.94, z + 0.04)], "timber")


@shape("cask", 3, who="cellarer", breaks="staves and hoops", weight=260)
def cask(k, v):
    if v < 2:
        r, high = ((0.31, 0.88), (0.42, 1.18))[v]
        k.barrel((0, r + 0.06, -high / 2), r, high, (0, 0, 1), hoops=4 + v, sides=14 if not k.far else 18)
        for z in (-0.28 * high, 0.27 * high) if not k.far else (0.0,):
            k.box((0, 0.05 if not k.far else 0.025, z), (r * 2.1, 0.1 if not k.far else 0.05, 0.12 if not k.far else 0.6), "timber", 0.04, 0.008)
            for e in (-1, 1) if not k.far else ():
                chock(k, e * r * 0.52, 0.085, z, e)
        if k.near:
            k.lathe([(0.022, 0), (0.03, 0.05), (0.02, 0.09)], 5, "timber", (0.02, r * 0.45, high / 2 - 0.05), (0, 0, 1))
            k.lathe([(0.034, r * 0.9), (0.03, r + 0.02)], 5, "timber", (0, r + 0.06, 0.03), (0.15, 1, 0))
        return
    for x, y, r, high in ((-0.36, 0.42, 0.32, 0.9), (0.37, 0.43, 0.33, 0.94), (0.0, 0.975, 0.31, 0.88)):
        if k.far:
            k.lathe([(r * 0.95, -high / 2), (r * 0.95, high / 2)], 18, "timber", (x, y, 0.05 * x), (0, 0, 1))
            continue
        k.barrel((x, y, -high / 2 + 0.05 * x), r, high, (0, 0, 1), sides=12, hoops=4 if x or not k.near else 3, turn=x)
    if k.near:
        for x, y, z in ((-0.36, 0.42, 0.44), (0.37, 0.43, 0.485), (0.0, 0.975, 0.44)):
            k.lathe([(0.02, -0.06), (0.026, 0.045)], 5, "timber", (x + 0.03, y - 0.17, z), (0, 0, 1))
    for z in (-0.27, 0.28) if not k.far else (0.0,):
        k.beam((-0.78, 0.07 if not k.far else 0.045, z), (0.8, 0.075 if not k.far else 0.045, z + 0.02), 0.13 if not k.far else 0.6, 0.14 if not k.far else 0.09)
        for e in (-1, 1) if not k.far else ():
            chock(k, e * 0.61, 0.13, z, e, 0.15)


@shape("tub", 3, who="cooks, washers", breaks="staves and hoops", weight=90)
def tub(k, v):
    low, top, high = ((0.355, 0.42, 0.45), (0.345, 0.315, 0.58), (0.47, 0.55, 0.38))[v]
    n = (14, 12, 15)[v]
    wide = 1 + 0.16 * np.sin(np.arange(n) * 2.3 + v)
    half = n // 2
    wide[0] = wide[half] = 1.05
    wide[1:half] *= (n / 2 - 1.05) / wide[1:half].sum()
    wide[half + 1:] *= (n / 2 - 1.05) / wide[half + 1:].sum()
    k.vat(low, top, high, n, ((0.05, 2), (0.66, 2 + (v == 1))), 0.019, 0.026, ("water", "food", "water")[v], (0.74, 0.76, 0.7)[v], (0, half), 0.115, turn=-math.pi * 1.05 / n, wide=wide, pitch=0.03, base=0.03, lumps=(0, 0.05, 0)[v])
    if k.near:
        for e in (-1, 1):
            k.carve([(x, high + y, z) for x in (e * (top - 0.07), e * (top + 0.05)) for y, z in ((0.03, -0.042), (0.03, 0.042), (0.066, -0.034), (0.07, 0.036))])
    else:
        for e in (-1, 1):
            k.hull([(e * (top - 0.028), high - 0.06, z) for z in (-0.075, 0.075)] + [(e * (top + 0.004), high - 0.06, z) for z in (-0.075, 0.075)] + [(e * (top + q), high + 0.115, z) for z in (-0.075, 0.075) for q in (-0.02, 0.01)][: 4 if k.mid else 2], "timber")


@shape("bucket", 3, who="anyone", breaks="staves", weight=9)
def bucket(k, v):
    if v == 0:
        k.bucket(r=0.15, high=0.27, fill="water")
    elif v == 1:
        n, low, top, high = 9, 0.15, 0.136, 0.27
        k.vat(low, top, high, n, ((0.03, 2), (0.7, 2)), 0.015, 0.018, turn=-math.pi / 2 - math.pi / n, pitch=0.026)
        if k.far:
            k.box((0, high + 0.06, -top + 0.01), (0.07, 0.17, 0.02))
        else:
            q = [(-0.045, -0.045), (0.044, -0.045), (0.034, 0.05), (0.0265, 0.148), (0.013, 0.172), (-0.014, 0.17), (-0.0275, 0.146), (-0.035, 0.05)]
            q = q if k.near else [q[0], q[1], q[3], q[6]]
            with k.at(0.002, high, -top + 0.008, tilt=-0.05):
                k.prism(q, -0.0125, 0.0125)
    else:
        with k.at(0, 0.135, 0, tilt=1.45):
            k.bucket((0, -0.14, 0), 0.15, 0.28)


@shape("trough", 3, who="horses, pigs", breaks="boards", weight=120)
def trough(k, v):
    long, wide, high = ((1.7, 0.42, 0.34), (2.3, 0.5, 0.42), (1.3, 0.55, 0.46))[v]
    stuff = "stone" if v == 2 else "timber"
    t = 0.09 if v == 2 else 0.045
    lift = 0.0 if v == 2 else 0.12
    if not k.near:
        a, b, c = long / 2, wide * 0.44, wide * 0.52
        full = lift + high * (0.6 if v < 2 else 0.42)
        k.stack([[(x * a, lift, -z * b) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))], [(x * a, lift + high, -z * c) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))], [(x * (a - t), lift + high, -z * (c - t)) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))], [(x * (a - t), full, -z * (c - t)) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))]], [stuff, stuff, stuff, "water" if v < 2 else "food"])
        for x in (-long * 0.32, long * 0.3) if v < 2 else ():
            k.box((x, lift / 2 - 0.001, 0), (0.13, lift - 0.002, wide * 1.24), soft=0)
        return
    k.box((0, lift + t / 2, 0), (long, t, wide * 0.8), stuff)
    for e in (-1, 1):
        k.beam((-long / 2, lift + high * 0.52, e * wide * 0.43), (long / 2, lift + high * 0.51, e * wide * 0.44), t, high, stuff, (0, 1, e * 0.16), 1.4)
        k.box((e * (long / 2 - t * 0.8), lift + high * 0.5, 0), (t, high * 0.94, wide * 0.84), stuff)
    k.box((0, lift + high * (0.58 if v < 2 else 0.4), 0), (long - t * 2, 0.05, wide * 0.8), "water" if v < 2 else "food", soft=0.002)
    if v < 2:
        for x in (-long * 0.32, long * 0.3):
            k.beam((x, lift / 2, -wide * 0.62), (x + 0.03, lift / 2, wide * 0.62), 0.13, lift + 0.02)


@shape("basket", 5, who="cooks, refugees", breaks="wicker", weight=14)
def basket(k, v):
    if v == 0:
        k.basket(r=0.25, high=0.3, fill="food", sides=12)
    elif v == 1:
        low, r, high = 0.125, 0.215, 0.5
        def ring(t, e):
            q = low + (r - low) * t ** 0.8 + 0.014 * math.sin(math.pi * t)
            z = np.sin(e) * q * 0.96
            return np.c_[np.cos(e) * q * 1.06 + 0.012 * t, high * t + 0.02 * t * np.cos(e * 1 - 1.2), np.maximum(z, -0.62 * q) + 0.02 * t]
        if k.far:
            k.stack([ring(t, TAU * np.arange(6) / 6 + 0.52) for t in (0.0, 1.0)], ["wicker", "wicker"])
            k.tube([(-r * 0.93, high - 0.03, 0.02), (-r * 0.6, high + 0.13, 0.02), (r * 0.6, high + 0.13, 0.02), (r * 0.93, high - 0.03, 0.02)], 0.018, 3, "wicker")
            return
        k.weave(ring, np.linspace(0, 0.93, 18 if k.near else 6), 0.0085, 0.018, [(0.1, -0.016, 0.0, "wicker", 0.0)], n=12 if k.near else 8)
        a = np.linspace(0, math.pi, 8 if k.near else 6)
        k.tube(np.r_[[(r * 1.06 + 0.008, high - 0.05, 0.03)], np.c_[np.cos(a) * r * (1.05 - 0.08 * np.sin(a)) + 0.012, high + 0.01 + np.sin(a) ** 0.8 * 0.13, 0.03 + 0.025 * np.sin(a * 2)], [(-r * 1.06 + 0.016, high - 0.05, 0.03)]], 0.0135, 3, "wicker")
    elif v == 2:
        k.basket(r=0.33, high=0.15, flare=1.15, ears=False, sides=12)
        for i in range(6):
            a = i * 1.1
            k.lathe([(0, 0), (0.085, 0.02), (0.075, 0.07), (0, 0.095)], 7, "food", (0.16 * math.cos(a), 0.06 + 0.02 * (i % 2), 0.16 * math.sin(a)))
    elif v == 3:
        with k.at(0, 0.2, 0, tilt=1.38):
            k.basket((0, -0.16, 0), r=0.21, high=0.33, flare=1.12, sides=10)
    else:
        x, z, high = 0.4, 0.245, 0.3
        def ring(t, e):
            a = np.linspace(0, TAU, 721)[:-1]
            q = np.c_[np.sign(np.cos(a)) * np.abs(np.cos(a)) ** 0.55, np.sign(np.sin(a)) * np.abs(np.sin(a)) ** 0.55]
            m = np.r_[0, np.cumsum(np.linalg.norm(np.diff(np.r_[q, q[:1]] * (x, z), axis=0), axis=1))]
            q = q[np.searchsorted(m, (e / TAU + 0.02) % 1 * m[-1]).clip(0, 719)]
            if t <= 1:
                g = 0.92 + 0.09 * math.sin(math.pi * min(1, 0.2 + t * 0.6))
                return np.c_[q[:, 0] * x * g + 0.012 * t, high * t + 0 * e, q[:, 1] * z * g - 0.008 * t]
            h, o = {2: (0.0, 0.03), 3: (0.034, 0.03), 4: (0.075, -0.1)}[int(t)]
            p = np.c_[q[:, 0] * (x + o), 0 * e, q[:, 1] * (z + o)] @ ry(-0.05)
            return p + np.c_[0 * e + 0.02, high + h - 0.03 * p[:, 0] + 0.02 * p[:, 2], 0 * e + 0.012]
        if k.far:
            k.stack([ring(t, TAU * np.arange(6) / 6 + 0.5) for t in (0, 3, 4)], ["wicker"] * 3)
            return
        if k.mid:
            k.weave(ring, (0, 0.5, 0.97), 0.008, 0, [(q, 0.0, 0.0, "wicker", 0.0) for q in (2, 3, 4)], n=8)
        if k.near:
            k.weave(ring, np.linspace(0, 0.97, 10), 0.0095, 0, n=18)
            nu, nv = 8, 10
            u, w = (q.ravel() for q in np.meshgrid(np.linspace(-1, 1, nu), np.linspace(-1, 1, nv), indexing="ij"))
            i, j = (q.ravel() for q in np.meshgrid(np.arange(nu), np.arange(nv), indexing="ij"))
            odd = np.where((i + j) % 2, 1.0, -1.0)
            edge = (i == 0) | (i == nu - 1) | (j == 0) | (j == nv - 1)
            p = np.c_[u * (x + 0.032) * (1 - 0.09 * np.abs(w) ** 4), 0.03 + 0.05 * (1 - u ** 4) * (1 - w ** 2) + odd * np.where(edge, 0.005, 0.0115), w * (z + 0.032) * (1 - 0.13 * np.abs(u) ** 4)]
            m = np.arange(nu * nv).reshape(nu, nv)
            rim = np.r_[m[:, 0], m[-1, 1:], m[-2::-1, -1], m[0, -2:0:-1]]
            low = p[rim] * (1.0, 0, 1.0)
            p = np.r_[p, low] @ ry(-0.05)
            p = p + np.c_[np.full(len(p), 0.014), high * 0.97 + 0.026 - 0.03 * p[:, 0] + 0.02 * p[:, 2], np.full(len(p), 0.008)]
            a, b, c, d = m[:-1, :-1].ravel(), m[1:, :-1].ravel(), m[1:, 1:].ravel(), m[:-1, 1:].ravel()
            f = np.where((odd[a] < 0)[:, None], np.c_[a, b, c, a, c, d], np.c_[a, b, d, b, c, d]).reshape(-1, 3)
            r = np.arange(len(rim))
            g = np.roll(r, -1)
            n = nu * nv
            k.mesh(p, np.r_[f, np.c_[rim[g], rim, n + r], np.c_[rim[g], n + r, n + g], np.c_[np.full(len(r) - 2, n), n + r[2:], n + r[1:-1]]], "wicker")
            for a in (-1, 1):
                k.tube([(a * (x * 0.92 + 0.08 * math.sin(t) ** 0.8) + 0.008, 0.222 - 0.062 * math.sin(t), -0.1 * math.cos(t)) for t in np.linspace(0, math.pi, 6)], 0.0135, 3, "rope")


@shape("sack", 5, who="cooks, millers", breaks="spilled grain", weight=55)
def sack(k, v):
    k.sack(pose=("stand", "slump", "lie", "open", "stand")[v], wide=(0.44, 0.47, 0.44, 0.44, 0.36)[v], tall=(0.7, 0.72, 0.74, 0.5, 0.58)[v], sides=12 if v != 1 else 10)
    if v == 3 and k.near:
        k.heap(0.19, 0.155, 0.06, "food", (0, 0.42, 0), 9, 2, sink=0.05)
    if v == 1:
        k.sack((-0.42, 0, 0.1), 0.42, 0.7, 0.5, "lie", sides=8, rows=6)


@shape("sacks", 4, who="cooks, millers", breaks="spilled grain", weight=330)
def sacks(k, v):
    if k.far and v < 2:
        def lump(x, y, z, a, b, c):
            k.hull([(x + e * a * q, y + h * b, z + g * c * q) for h, q in ((0, 0.96), (0.6, 1.0), (1.0, 0.84)) for e in (-0.5, 0.5) for g in (-0.5, 0.5)][: 12], "cloth")
        if v == 0:
            lump(0, 0, 0, 1.36, 0.205, 0.78)
            lump(0, 0.206, 0, 0.9, 0.19, 0.76)
            lump(0, 0.397, 0, 0.46, 0.2, 0.74)
        else:
            lump(0, 0, -0.11, 1.62, 0.4, 0.44)
            lump(0.1, 0.401, -0.11, 0.76, 0.2, 0.44)
            lump(0.34, 0, 0.3, 0.42, 0.66, 0.36)
        return
    if v == 0:
        for x, z, a in ((-0.45, 0, 0.05), (0.0, 0.03, math.pi - 0.08), (0.46, -0.02, 0.1)):
            k.sack((x, 0, z), 0.47, 0.8, a, "lie", sides=10)
        for x, z, a in ((-0.24, 0.02, math.pi - 0.1), (0.22, -0.04, 0.07)):
            k.sack((x, 0.2, z), 0.46, 0.78, a, "lie", sides=10, press=0.045)
        k.sack((0.0, 0.395, 0), 0.45, 0.76, 0.2, "lie", sides=10, press=0.045)
    elif v == 1:
        for i, (x, z, a, y) in enumerate(((-0.42, -0.1, 1.5, 0), (0.4, -0.12, 1.65 + math.pi, 0), (-0.36, -0.1, 1.45 + math.pi, 0.205), (0.42, -0.1, 1.6, 0.2), (0.1, -0.11, 1.7, 0.4))):
            k.sack((x, y, z), 0.45, 0.78, a, "lie", sides=10, press=0.02 * (y > 0))
        k.sack((0.34, 0, 0.36), 0.42, 0.68, 2.6, "stand", sides=10)
        k.sack((-0.28, 0, 0.36), 0.42, 0.68, 0.8, "slump", sides=10)
    elif v == 2:
        for x, z, a, p in ((-0.36, -0.14, 0.3, "stand"), (0.12, -0.2, 2.0, "stand"), (0.55, -0.1, 1.2, "slump"), (-0.12, 0.24, 1.9, "slump")):
            k.sack((x, 0, z), 0.43, 0.7, a, p, sides=10)
    else:
        for i in range(9):
            row, col = (0, i) if i < 4 else (1, i - 4) if i < 7 else (2, i - 7)
            k.sack((-0.68 + col * 0.46 + row * 0.23, row * 0.19, 0.04 * math.sin(i * 2.4)), 0.46, 0.76, 0.1 * math.sin(i * 3.1), "lie", sides=8, rows=6)


def ark(k):
    x, y, z = 0.7, 0.5, 0.48
    top = y - 0.032
    if not k.near:
        k.box((0, (top + 0.06) / 2, 0), (x, top - 0.06, z)) if k.far else None
        for e in (-1, 1) if k.mid else ():
            k.box((0, (top + 0.065) / 2, e * (z / 2 - 0.015)), (x, top - 0.065, 0.03))
            k.box((e * (x / 2 - 0.03), top / 2, 0), (0.03, top, z - 0.04))
        k.board((-x / 2 - 0.04, y - 0.016, 0.012), (x / 2 + 0.04, y - 0.016, -0.01), z + 0.07, 0.032)
        return
    k.box((0, 0.1, 0), (x - 0.08, 0.026, z - 0.06))
    for e in (-1, 1):
        with k.at(e * (x / 2 - 0.035), 0, 0, turn=math.pi / 2):
            m = 0.02 * e
            a = z / 2 - 0.03
            k.prism([(-a, 0), (-a + 0.1, 0.004), (m - 0.004, 0.085), (m - 0.004, top - 0.004), (-a, top)], -0.016, 0.015)
            k.prism([(m + 0.003, 0.088), (a - 0.09, 0.0), (a, 0.003), (a, top - 0.002), (m + 0.003, top)], -0.013, 0.018)
        s = 0.065
        for i, h in enumerate(((0.17, 0.115, 0.118), (0.105, 0.155, 0.14))[e > 0]):
            c = s + h / 2
            out = e * (z / 2 - 0.015 + k.j(0.003))
            k.board((-x / 2 + k.j(0.008), c + k.j(0.003), out), (x / 2 + k.j(0.008), c + k.j(0.003), out + k.j(0.003)), h - 0.005, 0.03, (0, 0, 1), wear=1.3)
            for a in (-1, 1):
                k.box((a * (x / 2 - 0.036), c + k.j(0.02), e * (z / 2 + 0.003)), (0.022, 0.022, 0.018), "timber", 0, 0.002, 0, 0.7)
            s += h
    with k.at(0.008, y - 0.016, 0.006, turn=0.035, roll=0.008):
        k.board((-x / 2 - 0.045, 0, -0.127), (x / 2 + 0.035, 0.002, -0.125), 0.295, 0.029, bow=0.004, wear=1.2)
        k.board((-x / 2 - 0.035, 0.002, 0.146), (x / 2 + 0.05, 0, 0.15), 0.246, 0.032, bow=-0.003, wear=1.2)
        for e in (-1, 1):
            k.beam((e * (x / 2 + 0.018), -0.028, -z / 2 - 0.018), (e * (x / 2 + 0.02), -0.028, z / 2 + 0.02), 0.032, 0.036)
            for q in (-0.17, 0.02, 0.19):
                k.box((e * (x / 2 + 0.019), 0.013, q), (0.02, 0.016, 0.02), "timber", 0.7, 0.002)


def coop(k):
    x, y, z = 0.9, 0.42, 0.54
    a, b = x / 2 - 0.03, z / 2 - 0.03
    if k.far:
        k.box((0, y / 2, 0), (x, y, z))
        return
    for e in (-1, 1):
        k.beam((-x / 2 - 0.02, 0.05, e * b), (x / 2 + 0.03, 0.05, e * b), 0.045, 0.05)
        k.beam((-x / 2 - 0.03, y - 0.045, e * b), (x / 2 + 0.02, y - 0.045, e * b), 0.036, 0.042)
        if k.near:
            k.beam((e * a, 0.05, -b), (e * a, 0.05, b), 0.036, 0.04)
        k.beam((e * a, y - 0.045, -b), (e * a, y - 0.045, b), 0.032, 0.036)
        for q in (-1, 1):
            k.beam((e * a, 0, q * b), (e * a + k.j(0.006), y - 0.01, q * b + k.j(0.006)), 0.048, 0.046, wear=1.4)
    many, side = (9, 5) if k.near else (3, 1)
    for e in (-1, 1):
        for i in range(1, many):
            q = -a + 2 * a * i / many + k.j(0.012)
            if e > 0 and k.near and i in (4, 5):
                continue
            k.pole((q, 0.055, e * b), (q + k.j(0.02), y - 0.05, e * b), 0.0125, 0.0105, "bark", 0, 3)
        for i in range(1, side):
            q = -b + 2 * b * i / side + k.j(0.01)
            k.pole((e * a, 0.055, q), (e * a, y - 0.05, q + k.j(0.015)), 0.012, 0.0105, "bark", 0, 3)
    k.box((0, 0.045, 0), (x - 0.08, 0.018, z - 0.06), soft=0.002)
    if k.near:
        for i, (q, w) in enumerate(((-0.205, 0.075), (-0.095, 0.06), (0.1, 0.07), (0.208, 0.062))):
            k.board((-x / 2 - 0.015 + k.j(0.02), y - 0.016, q), (x / 2 + 0.01 + k.j(0.02), y - 0.016, q + k.j(0.012)), w, 0.017, wear=1.3)
        k.board((-0.05, y - 0.002, 0.0), (0.44, y - 0.004, 0.02), 0.13, 0.018)
        k.board((-0.052, 0.09, b + 0.028), (-0.062, y + 0.012, b + 0.03), 0.17, 0.016, (0, 0, 1), wear=1.4)
        k.heap(0.36, 0.17, 0.05, "straw", (0.02, 0.055, 0.0), 9, 2, 0.3, sink=0.012)
        k.strew(7, 0.24)
    else:
        for q, w in ((-0.15, 0.16), (0.12, 0.2)):
            k.board((-x / 2, y - 0.014, q), (x / 2, y - 0.014, q), w, 0.02)


@shape("crate", 4, who="carriers", breaks="boards", weight=45)
def crate(k, v):
    if v < 2:
        return (ark, coop)[v](k)
    x, y, z = ((1.25, 0.32, 0.42), (0.55, 0.6, 0.5))[v - 2]
    k.box((0, 0.03 + 0.012, 0), (x - 0.03, 0.024, z - 0.03))
    n = max(2, round(y / 0.15))
    for e in (-1, 1):
        for i in range(n if k.near else 1):
            h = (y - 0.03) / (n if k.near else 1)
            c = 0.03 + h * (i + 0.5)
            k.board((-x / 2, c, e * (z / 2 - 0.012)), (x / 2, c, e * (z / 2 - 0.012 + k.j(0.004))), h * 0.95, 0.022, (0, 0, 1))
            k.board((e * (x / 2 - 0.014), c, -z / 2 + 0.02), (e * (x / 2 - 0.014), c, z / 2 - 0.02), h * 0.95, 0.022, (1, 0, 0))
        for a in (-1, 1):
            k.box((a * (x / 2 - 0.055), y / 2, e * (z / 2 - 0.045)), (0.06, y - 0.01, 0.045))
        k.beam((-x / 2 + 0.03, 0.015, e * (z / 2 - 0.07)), (x / 2 - 0.03, 0.015, e * (z / 2 - 0.07)), 0.07, 0.04)
    n = max(2, round(z / 0.17))
    for i in range(n if k.near else 1):
        w = z / (n if k.near else 1)
        q = -z / 2 + w * (i + 0.5)
        k.board((-x / 2 - 0.01, y + 0.01, q + k.j(0.004)), (x / 2 + 0.012, y + 0.01, q + k.j(0.008)), w * 0.95, 0.024)


@shape("chest", 3, who="household", breaks="boards", weight=70)
def chest(k, v):
    x, y, z = ((1.1, 0.44, 0.5), (0.85, 0.38, 0.42), (1.35, 0.5, 0.55))[v]
    lift = 0.06
    if k.near:
        k.box((0, lift + y / 2, 0), (x, y, z), soft=0.005)
        for e in (-1, 1):
            k.box((e * (x / 2 - 0.03), (lift + y) / 2, 0), (0.07, y + lift, z + 0.04))
    else:
        k.box((0, (lift + y) / 2, 0), (x + 0.01, y + lift, z + 0.02))
    if v == 2:
        k.box((0, lift + y + 0.03, 0), (x + 0.08, 0.055, z + 0.07))
    else:
        a = np.linspace(0, math.pi, 7 if k.near else 4)
        lid = [(math.cos(q) * (z / 2 + 0.02), lift + y + math.sin(q) * z * 0.27) for q in a]
        with k.at(turn=math.pi / 2):
            if v == 1:
                with k.at(-z / 2, lift + y, 0, roll=1.75):
                    k.prism([(c + z / 2, d - lift - y + 0.0) for c, d in lid], -x / 2 - 0.02, x / 2 + 0.02)
            else:
                k.prism(lid, -x / 2 - 0.03, x / 2 + 0.03)
    if k.near:
        for q in (-x * 0.3, x * 0.3):
            k.box((q, lift + y / 2, z / 2 + 0.004), (0.05, y, 0.014), "iron", soft=0.001)
        k.box((0, lift + y * 0.8, z / 2 + 0.01), (0.12, 0.13, 0.024), "iron", soft=0.001)


@shape("jar", 4, who="cooks", breaks="sherds", weight=22)
def jar(k, v):
    big = [(0, 0), (0.12, 0), (0.2, 0.14), (0.23, 0.32), (0.18, 0.47), (0.1, 0.54), (0.125, 0.6), (0.1, 0.59), (0.08, 0.5), (0, 0.48)]
    jug = [(0, 0), (0.075, 0), (0.115, 0.09), (0.11, 0.18), (0.055, 0.25), (0.065, 0.31), (0.05, 0.305), (0.04, 0.24), (0, 0.22)]
    if k.mid:
        big, jug = [(0.12, 0), (0.215, 0.18), (0.22, 0.36), (0.1, 0.54), (0.12, 0.6)], [(0.075, 0), (0.118, 0.12), (0.055, 0.25), (0.062, 0.31)]
    if k.far:
        big, jug = [(0.14, 0), (0.24, 0.28), (0.11, 0.6)], [(0.09, 0), (0.12, 0.13), (0.06, 0.31)]
    if v == 0:
        k.lathe(big, 12, "clay", wobble=0.03)
    elif v == 1:
        k.lathe(jug, 10, "clay", wobble=0.03)
        if not k.far:
            k.tube([(0.055, 0.27, 0), (0.13, 0.26, 0), (0.15, 0.19, 0), (0.105, 0.12, 0)][:: 1 if k.near else 2] + [(0.1, 0.11, 0)] * k.mid, 0.012, 5 if k.near else 3, "clay")
    elif v == 2:
        for x, z, s in ((-0.24, 0.02, 1.0), (0.2, -0.08, 0.8), (0.1, 0.27, 0.55)):
            k.lathe([(a * s, b * s) for a, b in big], 10, "clay", (x, 0, z), wobble=0.04, turn=x * 5)
    else:
        with k.at(0, 0.2, 0, tilt=1.42):
            k.lathe([(a, b - 0.3) for a, b in big], 11, "clay", wobble=0.03)


def pot(k, at, r, legs=True, fill="food"):
    x, y, z = at
    if k.far:
        k.lathe([(r * 0.6, 0), (r, r * 1.24)], 12, "iron", at)
        return
    q = [(0, 0), (r * 0.6, 0.06 * r), (r * 0.95, r * 0.42), (r, r * 0.75), (r * 0.86, r * 1.12), (r * 0.95, r * 1.24)]
    if k.near:
        q += [(r * 0.89, r * 1.24), (r * 0.8, r * 1.1), (0, r * 1.02)]
    k.lathe(q, 12, "iron", at)
    if k.near:
        a = np.linspace(0, math.pi, 9)
        k.tube(np.c_[x + np.cos(a) * r * 0.94, y + r * 1.17 + np.sin(a) * r * 0.75, 0 * a + z], 0.011, 4, "iron")


def fire(k, r=0.45, stones=9, wood=6, high=0.12):
    k.heap(r * (0.8 if not k.far else 1.1), r * (0.75 if not k.far else 1.05), high * 0.55, "ash", (0, 0, 0), 10, 2, sink=0.05)
    for i in range(stones if not k.far else 0):
        a = TAU * i / stones + k.j(0.12)
        k.rock((math.cos(a) * r, 0.05, math.sin(a) * r * 0.95), (0.2 + k.j(0.05), 0.17 + k.j(0.04), 0.17), points=10)
    for i in range(wood if k.near else 3 if k.mid else 0):
        a = TAU * i / wood + k.j(0.3)
        k.pole((math.cos(a) * r * 0.85, 0.07 + 0.03 * (i % 3), math.sin(a) * r * 0.85), (-math.cos(a) * 0.04, 0.12 + 0.02 * (i % 3), -math.sin(a) * 0.04), 0.035, 0.03, "bark", 0.03, 5)


@shape("cauldron", 3, who="cooks", breaks="nothing", weight=60, hot=True)
def cauldron(k, v):
    if v == 0:
        fire(k, 0.5)
        top = (0.02, 1.62, 0.0)
        for i in range(3):
            a = TAU * i / 3 + 0.5
            k.pole((math.cos(a) * 0.82, 0, math.sin(a) * 0.82), (top[0] - math.cos(a) * (0.08 if not k.far else -0.045), top[1] + 0.12, -math.sin(a) * (0.08 if not k.far else -0.045)), 0.032, 0.026, "bark", 0.012, 6)
        k.lash(top, 0.07, wide=0.1)
        pot(k, (0.02, 0.36, 0), 0.27)
        if not k.far:
            k.tube([(0.02, 0.86, 0), (0.02, 1.58, 0)], 0.012, 4, "iron")
    elif v == 1:
        fire(k, 0.42, 7, 7)
        for i in range(3):
            a = TAU * i / 3
            k.rock((math.cos(a) * 0.27, 0.13, math.sin(a) * 0.27), (0.2, 0.3, 0.2), points=10)
        pot(k, (0, 0.25, 0), 0.33)
        k.pole((0.12, 0.5, 0.1), (0.36, 1.02, 0.24), 0.018, 0.015, "timber", 0, 5)
    else:
        fire(k, 0.5, 9, 8)
        for e in (-1, 1):
            k.pole((e * 0.75, -0.25, 0.03 * e), (e * 0.72, 0.92, 0), 0.034, 0.03, "bark", 0.02, 6)
            for d in (-1, 1) if not k.far else ():
                k.pole((e * 0.72, 0.86, 0), (e * 0.72 + d * 0.06, 1.06, 0), 0.022, 0.018, "bark", 0, 5)
        k.pole((-0.95, 0.93 if not k.far else 0.97, 0), (0.98, 0.95 if not k.far else 0.98, 0), 0.024, 0.02, "iron", 0.005, 5)
        for x in (-0.25, 0.22):
            pot(k, (x, 0.42, 0), 0.17)
            if not k.far:
                k.tube([(x, 0.73, 0), (x, 0.93, 0)], 0.01, 4, "iron")


def tied(k, at, r, high, seed=0.0, n=12, ears=4, small=False):
    x, y, z = at
    n = k.n(n, 8, 5)
    e = TAU * np.arange(n) / n + 0.26
    way = seed * 2.0
    odd = np.where(np.arange(n) % 2, 1.0, -1.0) * k.near
    rows = []
    for t, a in ((0, 0.62), (0.1, 0.93), (0.34, 1.0), (0.6, 0.82), (0.82, 0.5), (0.95, 0.25)) if k.near and not small else ((0, 0.7), (0.24, 1.0), (0.62, 0.84), (0.93, 0.26), (1.22, 0.5)) if k.near else ((0, 0.62), (0.25, 1.0), (0.65, 0.8), (1.0, 0.2)) if k.mid else ((0, 0.7), (0.35, 1.0), (1.2, 0.18)):
        full = math.sin(math.pi * min(1, t * 1.02))
        side = np.cos(e - way)
        d = 1 + 0.06 * np.cos(4 * (e - 0.79)) * (0.3 + t) + 0.09 * side * full + odd * (0.02 + 0.1 * t) * (t > 0) + (0 if k.far else 0.05 * noise(np.c_[np.cos(e) * 2 + seed, 0 * e + t * 2, np.sin(e) * 2], 1.0, k.seed))
        h = high * t - (0.13 * high * np.maximum(0, side + 0.2) * full if not k.far else 0) + odd * 0.006 * (t > 0)
        rows.append(np.c_[x + np.cos(e) * r * a * d + 0.05 * r * math.cos(way) * full, y + np.maximum(0, h) + 0 * e, z + np.sin(e) * r * a * d * 0.94])
    top = np.array([x, y + high * 0.97, z])
    k.stack(rows, ["cloth"] * len(rows), None, (None, top + (0, 0.02, 0) if small and k.near else None))
    if k.far or small:
        return
    if k.near:
        k.rock(top + (0, 0.012, 0), (0.105, 0.075, 0.095), "cloth", seed, 8)
    for i in range(0, ears, 1 if k.near else 2):
        a = 0.79 + i * TAU / ears + 0.35 * math.sin(i * 2.7 + seed)
        long = 0.125 + 0.03 * math.sin(i * 1.9 + seed)
        d, w = np.array([math.cos(a), 0, math.sin(a)]), np.array([-math.sin(a), 0, math.cos(a)])
        up = (0.075, 0.02, 0.06, -0.005)[i % 4]
        out = []
        for t, wide, thick, h in ((0.12, 0.022, 0.016, 0.02), (0.6, 0.05, 0.011, 0.025 + up), (1.0, 0.012, 0.006, up - 0.02 + 0.3 * up)) if k.near else ((0.12, 0.025, 0.014, 0.02), (1.0, 0.03, 0.008, up)):
            c = top + d * (0.025 + long * t) + (0, h, 0)
            out.append([c - w * wide, c - (0, thick, 0), c + w * wide, c + (0, thick, 0)])
        k.rings(out, "cloth")


def roll(k, long, r, y, stuff="cloth"):
    n = k.n(10, 7, 5)
    e = TAU * np.arange(n) / n + 0.5
    if not k.near:
        k.stack([np.c_[np.full(n, q * long), y + np.sin(e) * r * 0.86, np.cos(e) * r * 1.1] for q in (-0.5, 0.5)], [stuff] * 2)
        return
    step = np.linspace(0.0, -0.17, n)
    rows, what = [], []
    for q, a, s in ((-0.5, 0.98, 0), (-0.275, 1.05, 0), (-0.247, 0.85, 0), (-0.22, 1.05, 0), (0.21, 1.04, 0), (0.24, 0.84, 0), (0.268, 1.04, 0), (0.5, 0.98, 0)):
        d = 1 + step * (1.0 if a > 0.9 else 0.3) + 0.04 * noise(np.c_[np.full(n, q * 4), np.cos(e) * 2, np.sin(e) * 2], 1.0, k.seed)
        rows.append(np.c_[np.full(n, q * long) + 0.012 * np.sin(e * 2 + q * 9), y + np.maximum(-y, np.sin(e) * r * 0.86 * a * d), np.cos(e) * r * 1.12 * a * d])
        what.append("rope" if s else stuff)
    p = [np.concatenate(rows)]
    base = n * len(rows)
    f, g = [], []
    i = np.arange(n)
    j = (i + 1) % n
    for m in range(len(rows) - 1):
        a, b = m * n, (m + 1) * n
        f += [np.c_[a + i, a + j, b + j], np.c_[a + i, b + j, b + i]]
        g += [what[m]] * (2 * n)
    for end in (0, 1):
        rim = rows[-1 if end else 0]
        off = (len(rows) - 1) * n if end else 0
        sign = 1 if end else -1
        turns = n + 3
        c = np.array([0.0, y - 0.004, -0.01])
        ridge, groove = [], []
        for m in range(turns):
            a = e[0] + TAU * m / n
            t = 1 - (m + n * 0.55) / (n * 1.95)
            ridge.append((sign * (0.5 * long + 0.004 + 0.02 * (1 - t)), c[1] + math.sin(a) * r * 0.86 * t, c[2] + math.cos(a) * r * 1.12 * t))
            u = t + 0.26 * (1 if m < n else 0.8)
            groove.append((sign * (0.5 * long - 0.03), c[1] + math.sin(a) * r * 0.86 * min(u, 0.93), c[2] + math.cos(a) * r * 1.12 * min(u, 0.93)))
        a0, b0 = base, base + turns
        p += [np.array(groove), np.array(ridge)]
        base += 2 * turns
        t = []
        for m in range(n):
            if m < n - 1:
                t += [(off + m, off + m + 1, a0 + m + 1), (off + m, a0 + m + 1, a0 + m)]
        t += [(off + n - 1, off, a0 + n), (off + n - 1, a0 + n, a0 + n - 1), (off, a0, a0 + n)] if turns > n else []
        for m in range(turns - 1):
            t += [(a0 + m, a0 + m + 1, b0 + m + 1), (a0 + m, b0 + m + 1, b0 + m)]
        for m in range(n, turns - 1):
            t += [(b0 + m - n, b0 + m - n + 1, a0 + m + 1), (b0 + m - n, a0 + m + 1, a0 + m)]
        t += [(a0, b0, a0 + n)]
        inner = [b0 + m for m in range(turns - 1 - n, turns)]
        hub = base
        p.append(np.array([(sign * (0.5 * long + 0.0), c[1], c[2])]))
        base += 1
        loop = [a0 + turns - 1] + [b0 + m for m in range(turns - 1 - n, turns)]
        for q, w in zip(loop, loop[1:] + loop[:1]):
            t.append((q, w, hub))
        t = np.array(t)
        f.append(t if end else t[:, ::-1])
        g += [stuff] * len(t)
    k.mesh(np.concatenate(p), np.concatenate(f), g)


@shape("bundle", 3, who="refugees", breaks="cloth", weight=18)
def bundle(k, v):
    if v == 0:
        tied(k, (0, 0, 0), 0.245, 0.3, 0.3)
    elif v == 1:
        tied(k, (-0.22, 0, 0.03), 0.23, 0.3, 1.0)
        tied(k, (0.25, 0, -0.07), 0.27, 0.35, 2.1)
        tied(k, (0.08, 0, 0.32), 0.17, 0.22, 0.2)
    else:
        roll(k, 0.96, 0.145, 0.124)
        tied(k, (0.13, 0, 0.36), 0.16, 0.21, 0.7, 8, 0, True)


@shape("bale", 1, who="carriers", breaks="cloth", weight=90)
def bale(k, v):
    long, high, wide = 1.0, 0.55, 0.58
    n = k.n(14, 10, 6)
    e = TAU * np.arange(n) / n + (0.0 if not k.far else 0.52)
    q = lambda w, p: np.sign(w) * np.abs(w) ** p
    def ring(t, a, squash=1.0):
        c, s = q(np.cos(e), 0.55), q(np.sin(e), 0.55)
        d = 0 if k.far else 0.035 * noise(np.c_[np.full(n, t * 5), np.cos(e) * 2.2, np.sin(e) * 2.2], 1.0, k.seed)
        lean = 0.02 * math.sin(t * 5)
        return np.c_[np.full(n, t * long) + 0.014 * np.cos(e * 2 + t * 7) * k.near, np.maximum(0, high / 2 * (1 + s * a * (1 + d)) - 0.02 * (t > 0.2) * (s > 0)), c * wide / 2 * a * (1 + d) + lean]
    if not k.near:
        ts = ((-0.5, 0.86), (-0.42, 1.0), (0.42, 1.0), (0.5, 0.86)) if k.mid else ((-0.49, 0.97), (0.49, 0.97))
        k.stack([ring(t, a) for t, a in ts], ["cloth"] * len(ts))
        return
    rows, what = [ring(-0.5, 0.8), ring(-0.47, 0.96)], ["cloth", "cloth"]
    for i, c in enumerate((-0.29, 0.03, 0.31)):
        rows += [ring(c - 0.06, 1.02), ring(c - 0.014, 0.93), ring(c, 0.965), ring(c + 0.014, 0.93), ring(c + 0.06, 1.02)]
        what += ["cloth", "rope", "rope", "cloth", "cloth"]
    rows += [ring(0.47, 0.97), ring(0.5, 0.79)]
    what += ["cloth", "cloth"]
    k.stack(rows, what, None, ((-0.485 * long, high * 0.5, 0.02), (0.487 * long, high * 0.48, -0.01)))
    top, z = high * 0.985, 0.03
    line = [(-0.525, 0.5), (-0.5, 0.9), (-0.42, 1.005), (-0.29, 0.965), (-0.12, 1.02), (0.03, 0.965), (0.17, 1.0), (0.31, 0.93), (0.42, 0.97), (0.5, 0.87), (0.53, 0.5), (0.49, 0.08), (0.4, 0.02), (-0.4, 0.02), (-0.49, 0.08)]
    k.tube([(x * long, max(0.012, y * high + 0.011 * (y > 0.8)), z + 0.012 * math.sin(x * 9)) for x, y in line], 0.0125, 3, "rope", True)
    k.rock((0.03, top + 0.012, z), (0.06, 0.045, 0.055), "rope", 0.4, 8)
    k.cord([(0.03, top + 0.018, z), (0.075, top + 0.032, z + 0.05), (0.13, top + 0.026, z + 0.075), (0.17, top + 0.024, z + 0.13)], 0.009)


@shape("pot", 1, who="refugees", breaks="shards", weight=6)
def cookpot(k, v):
    y = 0.045
    if k.far:
        k.lathe([(0.09, 0), (0.15, 0.13), (0.11, 0.29)], 15, "clay")
        return
    k.lathe([(0.07, y), (0.134, y + 0.06), (0.14, y + 0.12), (0.098, y + 0.19), (0.122, y + 0.222), (0.092, y + 0.196)] if k.near else [(0.07, y), (0.142, y + 0.095), (0.1, y + 0.19), (0.12, y + 0.222)], 10, "clay", wobble=0.035)
    for i in range(3):
        a = TAU * i / 3 + 0.4
        c, s = math.cos(a), math.sin(a)
        k.tube([(c * 0.075, y + 0.03, s * 0.075), (c * 0.102, 0.0, s * 0.102)], (0.028, 0.017), 3, "clay")
    if k.near:
        for a in (0.3, 0.3 + math.pi):
            c, s = math.cos(a), math.sin(a)
            k.tube([(c * q, y + h, s * q) for q, h in ((0.106, 0.198), (0.166, 0.188), (0.128, 0.126))], 0.0105, 3, "clay")
    with k.at(0.024, y + 0.2285, 0.012, turn=0.9, roll=-0.012):
        k.lathe([(0.109, -0.004), (0.112, 0.009), (0.028, 0.024), (0.02, 0.036), (0.027, 0.054)] if k.near else [(0.11, 0.0), (0.026, 0.045)], 9, "clay", wobble=0.02)


@shape("ware", 2, who="cooks, refugees", breaks="shards", weight=2)
def ware(k, v):
    def bowl(x, z, r, turn=0.0, stuff="timber", y=0.0, n=8):
        h = r * 0.52
        if k.far:
            k.lathe([(r * 0.6, 0), (r, h)], 12, stuff, (x, y, z))
            return
        k.lathe([(r * 0.5, 0), (r * 0.88, h * 0.46), (r, h), (r * 0.6, h * 0.34)] if k.near else [(r * 0.5, 0), (r, h)], n, stuff, (x, y, z), wobble=0.03, turn=turn)
    if v == 0:
        bowl(-0.155, 0.055, 0.092)
        bowl(0.05, 0.1, 0.074, 0.6, n=7)
        if k.far:
            k.lathe([(0.06, 0), (0.04, 0.2)], 12, "clay", (0.02, 0, -0.085))
            k.box((0.185, 0.045, -0.01), (0.12, 0.09, 0.16), "food")
            return
        k.lathe([(0.042, 0), (0.067, 0.065), (0.029, 0.148), (0.04, 0.195), (0.02, 0.165)] if k.near else [(0.045, 0), (0.066, 0.07), (0.03, 0.15), (0.038, 0.195)], 8, "clay", (0.01, 0, -0.085), wobble=0.03)
        if k.near:
            k.tube([(-0.02, 0.172, -0.085), (-0.066, 0.162, -0.09), (-0.05, 0.085, -0.088)], 0.0085, 3, "clay")
        with k.at(0.165, 0, -0.05, turn=math.pi - 0.35):
            k.hull([(math.cos(a) * r, y, math.sin(a) * r * 1.05) for r, y, m in (((0.074, 0.0, 4), (0.093, 0.028, 6), (0.071, 0.066, 4), (0.028, 0.084, 2)) if k.near else ((0.08, 0.0, 3), (0.08, 0.05, 3), (0.03, 0.08, 2))) for a in np.linspace(0, math.pi, m)], "food")
        return
    if k.near:
        q, y = [], 0.0
        for i, r in enumerate((0.105, 0.1, 0.094)):
            h = r * 0.5
            q += [(r * 0.55, y)] * (i == 0) + [(r, y + h), (r * 0.84, y + h * 0.98)]
            y += 0.024
        k.lathe(q[:-1] + [(0.05, y + 0.006)], 8, "timber", (-0.11, 0, -0.02), wobble=0.035, lean=(0.05, -0.03))
    else:
        k.lathe([(0.055, 0), (0.105, 0.052), (0.096, 0.1), (0.05, 0.06)] if k.mid else [(0.07, 0), (0.105, 0.1)], 9 if k.mid else 15, "timber", (-0.11, 0, -0.02))
    for x, z, t in ((0.05, 0.12, 0.28), (0.1, 0.035, -0.12))[: 2 if not k.far else 1]:
        with k.at(x, 0, z, turn=t):
            if k.near:
                k.tube([(-0.13, 0.007, 0), (0.05, 0.012, 0)], (0.0065, 0.0085), 3, "timber")
            k.hull([(0.044 if k.near else -0.12, 0.014, -0.004), (0.044 if k.near else -0.12, 0.006, 0.004), (0.06, 0.016, 0.021), (0.063, 0.016, -0.022), (0.092, 0.017, 0.022), (0.093, 0.016, -0.02), (0.112, 0.016, 0.002), (0.068, 0.0, 0.0), (0.09, 0.0, 0.002)], "timber")
    with k.at(0.125, 0.043, -0.06, turn=-0.95, tilt=0, roll=-1.47):
        k.lathe([(0.03, -0.055), (0.044, 0.0), (0.041, 0.055), (0.028, -0.02)] if k.near else [(0.032, -0.055), (0.043, 0.055)], 8 if k.near else 12, "clay", wobble=0.03)
