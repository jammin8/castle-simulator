import math
import numpy as np
from kit import *
from timber import Bunch, lean, slab


def steps(k, a, b, wide, rung, r=0.034):
    a, b = np.asarray(a, float), np.asarray(b, float)
    d, long = unit(b - a), np.linalg.norm(b - a)
    for e in (-1, 1):
        k.pole(a + (e * wide / 2, 0, 0), b + (e * wide / 2 * 0.9, 0, 0), r, r * 0.86, "timber", 0.005, 6)
    n = int((long - 0.3) / rung)
    for i in range(n if not k.far else 0):
        c = a + d * (0.26 + i * rung + k.j(0.015))
        w = wide / 2 * (1 - 0.1 * (0.26 + i * rung) / long) - 0.004
        k.beam(c - (w, 0, 0), c + (w, 0, 0), 0.035, 0.028, "timber", d, 1.2)


def post(k, x, z, high, r=0.05, deep=0.45, lean=0.03):
    k.pole((x, -deep, z), (x + k.j(lean), high, z + k.j(lean)), r, r * 0.86, "bark", 0.008, 7)


def canvas(k, wide, z0, z1, back, front, sag, dip, pull, seed=0.0, nu=12, nv=9, bays=1, ties=4, scoop=0.05):
    def lie(a, b):
        a, b = a - 0.065 * math.sin(TAU * a * bays) / bays, 1 - (1 - b) ** 1.2
        t = 1 - (2 * ((a * bays) % 1) - 1) ** 2 if 0.001 < a < 0.999 else 0.0
        x = wide * (a - 0.5) * (1 - scoop * math.sin(math.pi * b) * abs(2 * a - 1) ** 3)
        y = back + (front - back) * b - sag * math.sin(math.pi * b) * (0.4 + 0.6 * math.sin(math.pi * a)) - dip * t * b * b * (1 + 0.12 * math.sin(a * 9 + seed))
        c = round(a * bays) / bays
        dx, dz = abs(a - c) * wide, (1 - b) * (z1 - z0)
        q = math.hypot(dx, dz)
        y -= 0.05 * math.exp(-q / 0.6) * min(1.0, q / 0.12) * (0.5 + 0.5 * math.cos(math.atan2(dz, dx) * 8 + seed))
        y -= 0.03 * math.sin(math.pi * a * ties) ** 2 * (1 - b) ** 5 if ties else 0
        return x, y, z0 + (z1 - z0) * b - pull * t * b * b + 0.012 * math.sin(a * 21 + seed) * b * (t > 0)
    k.sheet(nu, nv, lie, 0.017)


def tied(k, corner, pole, peg, r=0.042, guy=0.06):
    c, p, g = np.asarray(corner, float), np.asarray(pole, float), np.asarray(peg, float)
    d = unit((p - c) * (1, 0, 1))
    k.lash((p[0], p[1], p[2]), r * 1.17, wide=0.07)
    if k.near:
        n = np.array([-d[2], 0, d[0]])
        for e in (-1, 1):
            k.tube([c + n * e * 0.006 - d * 0.02, p + n * e * (r + 0.002) - d * 0.01], 0.008, 3, "rope")
        k.hull([c + n * 0.02 + (0, 0.02, 0), c - n * 0.02 + (0, 0.018, 0), c + d * 0.03, c - d * 0.03 + (0, -0.02, 0), c + n * 0.045 + (0, -0.12, 0) - d * 0.01, c - n * 0.035 + (0, -0.15, 0) + d * 0.004, c + d * 0.03 + (0, -0.1, 0)], "cloth")
    top = p + (0, guy, 0)
    k.rope(top, g + (0, 0.05, 0), 0.02, 0.0095, 2)
    e = unit((g - p) * (1, 0, 1))
    k.pole(g - e * 0.06 - (0, 0.2, 0), g + e * 0.045 + (0, 0.12, 0), 0.013, 0.02, "timber", 0, 4)


@shape("awning", 4, stand="post", who="sellers, workers", breaks="cloth and poles", weight=45, against="wall", cloth=True)
@lean
def awning(k, v):
    w, d, back, front = ((2.6, 1.9, 2.55, 1.95), (3.4, 2.1, 2.7, 2.05), (2.0, 1.6, 2.4, 1.9), (4.2, 2.3, 2.75, 2.1))[v]
    xs = (-w / 2, w / 2) if v < 3 else (-w / 2, 0.0, w / 2)
    k.beam((-w / 2 - 0.06, back, 0.04), (w / 2 + 0.06, back + 0.02, 0.04), 0.06, 0.07)
    canvas(k, w - 0.16, 0.02, d - 0.17, back + 0.08, front, (0.17, 0.2, 0.11, 0.2)[v], (0.17, 0.2, 0.13, 0.16)[v], (0.2, 0.26, 0.16, 0.2)[v], v * 1.7, 12 if v < 3 else 17, 9, len(xs) - 1)
    for i, x in enumerate(xs):
        s = x / (w / 2)
        q = 0.05 * s
        k.pole((x + q, -0.45, d - 0.1), (x + q * 1.6 + k.j(0.02), front + 0.16 + 0.05 * (i % 2), d - 0.07), 0.044, 0.036, "bark", 0.008, 7)
        tied(k, (s * (w / 2 - 0.08), front, d - 0.17), (x + q * 1.4, front + 0.01, d - 0.08), (x + s * (0.3 if v % 2 == 0 else 0.14), 0.0, d + (0.62 if v % 2 == 0 else 0.52)))


@shape("leanto", 4, stand="post", who="workers, beasts", breaks="boards and poles", weight=420, against="wall")
@lean
def leanto(k, v):
    w, d, back, front = ((3.0, 2.0, 2.75, 1.95), (4.2, 2.3, 2.95, 2.0), (2.4, 1.7, 2.5, 1.85), (3.6, 1.5, 2.45, 1.9))[v]
    n = max(2, round(w / 1.7) + 1)
    for i in range(n):
        x = -w / 2 + 0.08 + (w - 0.16) * i / (n - 1)
        post(k, x, d - 0.15, front, 0.065, 0.4, 0.02)
        if k.near and 0 < i or i == 0:
            s = 1 if i == 0 else -1
            k.beam((x, front - 0.45, d - 0.15), (x + s * 0.42, front - 0.02, d - 0.15), 0.05)
    k.beam((-w / 2 - 0.12, front + 0.05, d - 0.15), (w / 2 + 0.13, front + 0.03, d - 0.15), 0.11, 0.12, bow=-0.015)
    k.beam((-w / 2 - 0.05, back, 0.05), (w / 2 + 0.05, back - 0.02, 0.05), 0.09, 0.12)
    m = max(3, round(w / 0.62) + 1)
    pitch = (front + 0.11 - back - 0.06) / (d - 0.2)
    top = lambda z: back + 0.1 + pitch * (z - 0.05)
    for i in range(m if not k.far else 2):
        m2 = m if not k.far else 2
        x = -w / 2 + 0.05 + (w - 0.1) * i / (m2 - 1)
        k.pole((x, top(0.03), 0.03), (x + k.j(0.03), top(d + 0.18), d + 0.18), 0.04, 0.034, "bark", 0.004, 6)
    if v in (0, 3):
        rows = 6
        for i in range(rows if k.near else 1):
            q = rows if k.near else 1
            z0, z1 = 0.02 + (d + 0.28) * i / q, 0.02 + (d + 0.28) * (i + 1) / q + (0.07 if k.near else 0)
            for a, b in (((-w / 2 - 0.15, 0.12 * w), (0.12 * w, w / 2 + 0.16)) if i % 2 and k.near else ((-w / 2 - 0.13, -0.1 * w), (-0.1 * w, w / 2 + 0.14)) if k.near else ((-w / 2 - 0.13, w / 2 + 0.13),)):
                y0, y1 = top(z0) + 0.055 + 0.0, top(z1) + 0.055 + (0.024 if k.near else 0)
                k.hull([(x + k.j(0.012), y + h, z) for x in (a, b) for y, z in ((y0, z0), (y1, z1 + k.j(0.015))) for h in (0, 0.026)], "timber")
    else:
        q = 6 if k.near else 1
        for i in range(q):
            z0, z1 = 0.02 + (d + 0.3) * i / q, 0.02 + (d + 0.3) * (i + 1) / q
            nx = 9 if k.near else 2
            rows = []
            for j in range(nx):
                x = -w / 2 - 0.16 + (w + 0.32) * j / (nx - 1)
                y0, y1 = top(z0) + 0.04, top(z1) + 0.04
                t = 0.15 + k.j(0.018)
                rows.append([(x, y0, z0), (x, y0 + t * 0.75, z0), (x, y1 + t + k.j(0.012), z1 + 0.05 + k.j(0.035)), (x, y1 + 0.02, z1 + 0.05 + k.j(0.02))])
            k.rings(rows, "thatch")
    if v == 1:
        for i in range(9 if k.near else 1):
            q = 9 if k.near else 1
            z = 0.1 + (d - 0.3) * (i + 0.5) / q
            k.board((-w / 2, 0.02 + k.j(0.02), z), (-w / 2, top(z) - 0.06, z), (d - 0.3) / q * 0.96, 0.026, (1, 0, 0))
        for y in (0.5, 1.6):
            k.beam((-w / 2 + 0.04, y, 0.05), (-w / 2 + 0.04, y, d - 0.15), 0.05, 0.07)


def tray(k, at, r, high):
    k.lathe([(r * 0.8, 0), (r * 0.84, high * 0.3), (r * 0.98, high * 0.34), (r * 0.9, high * 0.62), (r * 1.06, high * 0.68), (r * 1.02, high), (r * 0.93, high), (r * 0.85, high * 0.7)], 10, "wicker", at, wobble=0.06)
    for i in range(5 if k.near else 0):
        a = i * 2.39996
        q = r * 0.5 * (i > 0)
        k.rock((at[0] + math.cos(a) * q, at[1] + high * 0.85, at[2] + math.sin(a) * q), (r * 0.62, r * 0.5, r * 0.56), "food", a, 8)


@shape("stall", 4, stand="post", who="sellers", breaks="boards and cloth", weight=95, cover=0.9, cloth=True)
@lean
def stall(k, v):
    w, d, back, front = ((2.0, 1.15, 2.35, 2.0), (2.5, 1.2, 2.2, 2.35), (1.7, 1.0, 2.2, 1.95), (2.2, 1.1, 2.25, 2.25))[v]
    for x in (-w / 2, w / 2):
        post(k, x, -d / 2, back, 0.036, 0.35)
        post(k, x, d / 2, front, 0.036, 0.35)
    for z in (-d / 2 + 0.07, d / 2 - 0.07):
        k.beam((-w / 2 - 0.06, 0.757, z), (w / 2 + 0.06, 0.757, z), 0.05)
    k.pole((-w / 2 - 0.1, back - 0.085, -d / 2), (w / 2 + 0.1, back - 0.085, -d / 2), 0.026, 0.024, "bark", 0.006, 6)
    for i in range(3 if k.near else 1):
        q = 3 if k.near else 1
        k.board((-w / 2 - 0.12, 0.802, -d * 0.3 + d * 0.32 * i if q > 1 else 0), (w / 2 + 0.1, 0.802, -d * 0.3 + d * 0.32 * i if q > 1 else 0), d * 0.295 if q > 1 else d * 0.9, 0.034)
    if v < 3:
        canvas(k, w - 0.02, -d / 2 - 0.09, d / 2 - 0.06, back, front - 0.06, 0.1, (0.15, 0.17, 0.13)[v], 0.13, v * 2.1 + 0.5, 11, 8, 1, 2, 0.04)
        for e in (-1, 1):
            tied(k, (e * (w / 2 - 0.05), front - 0.06, d / 2 - 0.06), (e * w / 2, front - 0.05, d / 2), (e * (w / 2 + 0.26), 0.0, d / 2 + 0.4), 0.034, 0.03)
    else:
        k.sheet(7, 9, lambda a, b: (-w / 2 - 0.08 + a * (w + 0.16), back + 0.35 - abs(b - 0.5) * 0.98 + 0.03 * math.sin(a * 9), -d / 2 - 0.18 + b * (d + 0.36)))
        k.pole((-w / 2 - 0.12, back + 0.32, 0), (w / 2 + 0.12, back + 0.33, 0), 0.028, 0.026, "bark", 0, 6)
        for x in (-w / 2, w / 2):
            k.pole((x, back - 0.08, 0), (x, back + 0.33, 0), 0.026, 0.024, "bark", 0, 5)
            k.pole((x, back - 0.08, -d / 2), (x, back - 0.08, d / 2), 0.026, 0.024, "bark", 0, 5)
    top = 0.8215
    if v == 0:
        for i in range(6 if k.near else 2):
            k.lathe([(0, 0), (0.1, 0.02), (0.09, 0.075), (0, 0.1)], 6, "food", (-0.8 + (i % 4) * 0.23, top + 0.0, -0.22 + 0.25 * (i // 4)), wobble=0.1)
        tray(k, (0.5, top, 0.0), 0.21, 0.15)
        k.sack((-0.5, 0, 0.1), 0.42, 0.66, 0.3, "stand", sides=8, rows=5)
    elif v == 1:
        for i in range(4):
            r = 0.1 + 0.03 * (i % 2)
            k.lathe([(0, 0), (r * 0.6, 0), (r, r), (r * 0.6, r * 1.9), (r * 0.65, r * 2.2), (0, r * 2.1)], 8, "clay", (-0.9 + i * 0.32, top, 0.1 * math.sin(i * 2)))
        k.lathe([(0, -0.35), (0.08, -0.34), (0.08, 0.34), (0, 0.35)], 8, "cloth", (0.75, top + 0.08, 0), (0.2, 0, 1), wobble=0.08)
        k.box((0.5, 0.2, 0.05), (0.6, 0.38, 0.5), turn=0.15)
    elif v == 2:
        k.beam((-w / 2, back - 0.12, -d / 2 + 0.03), (w / 2, back - 0.12, -d / 2 + 0.03), 0.04)
        for i in range(4):
            x = -0.6 + i * 0.38
            h = 0.5 + 0.08 * math.sin(i * 3)
            k.lathe([(0.012, 0), (0.05, -0.12), (0.085, -h * 0.7), (0.03, -h), (0, -h - 0.02)], 7, "food", (x, back - 0.13, -d / 2 + 0.05), (0, 1, 0), 0.6, 0.12, i)
        k.lathe([(0.2, 0), (0.19, 0.12)], 10, "timber", (0.3, top, 0.05))
    else:
        for i in range(3):
            tray(k, (-0.72 + i * 0.68, top, 0.02 * i), 0.24, 0.14)
        tray(k, (0.55, 0, 0.05), 0.26, 0.34)


@shape("hurdle", 4, stand="post", who="beasts", breaks="wicker", weight=22, cover=0.6)
@lean
def hurdle(k, v):
    long, high = ((1.9, 1.08), (1.9, 1.0), (1.35, 1.1), (2.2, 1.05))[v]
    n = round(long / 0.32)
    slack = (0.0, 0.05, 0.02, -0.05)[v]
    bow = lambda x: slack * math.cos(math.pi * x / long)
    if k.far:
        k.box((0, high / 2 - 0.01, bow(0) * 0.6), (long + 0.08, high * 0.96, 0.07), "wicker")
        for e in (-1, 1):
            k.pole((e * long / 2, -0.32, 0), (e * long / 2, high + 0.12, 0), 0.03, 0.02, "bark", 0, 3)
        return
    xs = [-long / 2 + long * i / n + (0.02 * math.sin(i * 2.7 + v) if 0 < i < n else 0) for i in range(n + 1)]
    thick = [0.027 if i in (0, n) else 0.018 for i in range(n + 1)]
    for i, x in enumerate(xs):
        edge = i in (0, n)
        k.pole((x, -0.32 if edge else -0.02, bow(x)), (x + k.j(0.015), high + (0.13 if edge else 0.05 + 0.03 * math.sin(i * 4.1 + v)), bow(x)), thick[i], thick[i] * 0.72, "bark", 0, 5 if k.near else 3)
    rows = (25, 24, 26, 25)[v] if k.near else 8
    thin = 1.0 if k.near else 0.4
    pitch = (high - 0.03) / rows
    q = Bunch()
    for j in range(rows):
        y = 0.018 + pitch * (j + 0.5)
        size = pitch * 0.555
        o = 1 if (j * 7 + v) % 3 else -1
        flip = 1 if j % 2 else -1
        first, last = 0, n
        if v == 1 and j > rows * 0.74:
            last = n - 1 - int((j - rows * 0.74) * 0.75)
        line, fat = [], []
        put = lambda x, z, w=1.0: (line.append((x, y + 0.003 * math.sin(x * 9 + j), z + bow(x))), fat.append(size * w))
        butt = 1.05 if (j * 5) % 7 < 4 else 0.88
        off = lambda i: (thick[i] * (1.0 - 0.25 * y / high) + 0.0015 + size * thin * (1.0 if o * (1 if (i + j) % 2 else -1) < 0 else 0.5)) * (1 if (i + j) % 2 else -1)
        a = off(first)
        style = (j * 11 + v * 3) % 5 if k.near else 0
        out = 0.05 + 0.1 * ((j * 0.618 + v * 0.3) % 1)
        if style == 1:
            line += [(xs[0] + 0.1, y, -a * 1.12 + bow(xs[0])), (xs[0] + 0.012, y, -a * 1.1 + bow(xs[0])), (xs[0] - 0.052, y, -a * 0.55)]
            fat += [size * 0.72, size * 0.85, size * 0.9]
            put(xs[0] - 0.05, a * 0.6, 0.92)
        else:
            put(xs[0] - (out if style in (2, 3) else 0.035), a * (1.25 if style == 2 else 1.0), 0.9)
        for i in range(first, last + 1):
            put(xs[i], off(i), butt + (1.93 - 2 * butt) * i / n)
        b = off(last)
        style = (j * 7 + v * 2 + 2) % 5 if k.near else 0
        out = 0.05 + 0.1 * ((j * 0.387 + v * 0.7) % 1)
        if last < n:
            put(xs[last] + 0.05 + 0.6 * out, b * 0.7, 0.62)
        elif style == 1:
            put(xs[n] + 0.05, b * 0.6, 0.92)
            line += [(xs[n] + 0.052, y, -b * 0.55), (xs[n] - 0.012, y, -b * 1.1 + bow(xs[n])), (xs[n] - 0.1, y, -b * 1.12 + bow(xs[n]))]
            fat += [size * 0.9, size * 0.85, size * 0.72]
        else:
            put(xs[n] + (out if style in (2, 3) else 0.035), b * (1.3 if style == 2 else 1.0), 0.9)
        p = np.array(line)
        d = np.gradient(p, axis=0) * (1, 0, 1)
        d = d / np.linalg.norm(d, axis=1)[:, None]
        m = np.c_[-d[:, 2], 0 * d[:, 0], d[:, 0]] * o
        r = np.array(fat)[:, None]
        up = np.array([0, 0.866, 0])
        rings = np.stack([p + m * r * thin, p - m * r * thin * 0.5 + up * r, p - m * r * thin * 0.5 - up * r], 1)
        f = [(0, 1, 2), tuple(3 * (len(p) - 1) + i for i in (0, 2, 1))]
        for i in range(len(p) - 1):
            for g in range(3):
                h = (g + 1) % 3
                f += [(3 * i + g, 3 * i + 3 + g, 3 * i + h), (3 * i + h, 3 * i + 3 + g, 3 * i + 3 + h)]
        q.add(rings.reshape(-1, 3), f)
    q.give(k, "wicker")


@shape("rail", 3, stand="post", who="horses", breaks="poles", weight=40, cover=0.3)
@lean
def rail(k, v):
    long = (3.0, 2.2, 3.8)[v]
    xs = np.linspace(-long / 2 + 0.16, long / 2 - 0.16, 2 if v < 2 else 3)
    for i, x in enumerate(xs):
        k.pole((x, -0.45, 0), (x + 0.03 * (i - 0.5), 1.17 + 0.05 * (i % 2), 0.01), 0.066, 0.055, "bark", 0.006, 8, 2)
    pole = [(-long / 2 - 0.12, 1.005, 0.105), (-long * 0.2, 0.985, 0.112), (long * 0.18, 0.99, 0.1), (long / 2 + 0.14, 1.03, 0.108)]
    k.tube(pole, (0.05, 0.047, 0.043, 0.038), 7, "bark", rough=0.05)
    for x in xs:
        k.lash((x, 1.0, 0.042), 0.112, wide=0.1)
    if v:
        k.pole((-long / 2 - 0.1, 0.55, 0.095), (long / 2 + 0.1, 0.58, 0.1), 0.042, 0.034, "bark", 0.008, 6)
    for x, drop, turn, s in ((-0.52, 0.66, 0.3, 1), (0.46, 0.5, -0.5, -1)):
        x *= long / 3
        y = 0.99
        k.lash((x, y, 0.105), 0.057, (1, 0, 0), 0.075)
        z = 0.105 + 0.066
        t = np.linspace(0, 1, 7 if k.near else 2)
        k.cord(np.c_[x + 0.03 * s * np.sin(t * 2.6), y + 0.03 - drop * t, z + 0.02 * np.sin(t * 4.4)], 0.0135)
        c = np.array([x + 0.03 * s * math.sin(2.6), y + 0.03 - drop, z + 0.02 * math.sin(4.4)])
        if k.near:
            k.rock(c + (0, 0.004, 0), (0.045, 0.055, 0.042), "rope", points=9)
            a = TAU * np.arange(9) / 9
            k.tube(np.c_[c[0] + np.sin(a) * 0.075 * math.cos(turn), c[1] - 0.105 + np.cos(a) * 0.1, c[2] + np.sin(a) * 0.075 * math.sin(turn)], 0.011, 4, "rope", True)
            k.tube([(x - 0.045 * s, y - 0.055, z - 0.02), (x - 0.055 * s, y - 0.15, z + 0.004), (x - 0.04 * s, y - 0.26, z + 0.012)], (0.0115, 0.0115, 0.009), 4, "rope")


@shape("tent", 4, stand="post", who="refugees", breaks="cloth and poles", weight=38, cloth=True)
@lean
def tent(k, v):
    long, half, high = ((2.7, 1.15, 1.75), (2.2, 1.0, 1.5), (3.3, 1.35, 2.05), (2.0, 1.25, 1.35))[v]
    k.pole((-long / 2 + 0.05, -0.15, 0.02), (-long / 2 + 0.06, high + 0.12, 0), 0.034, 0.028, "bark", 0.01, 6)
    k.pole((long / 2 - 0.05, -0.15, -0.02), (long / 2 - 0.08, high + 0.12, 0), 0.034, 0.028, "bark", 0.012, 6)
    k.pole((-long / 2 - 0.1, high, 0), (long / 2 + 0.12, high + 0.02, 0), 0.028, 0.024, "bark", 0.008, 6)
    dip = 0.012
    def side(e, open_=0.0):
        def f(a, b):
            q = 1 if e > 0 else 1 + 0.08 * math.sin(a * 5)
            x = -long / 2 + a * long + 0.05 * math.sin(b * 4 + e)
            y = (high + 0.035) * (1 - b) - dip * math.sin(math.pi * a) * (1 - b) - (0.09 + 0.07 * math.sin(math.pi * a)) * math.sin(math.pi * b) + 0.02 * b + open_ * b
            free = math.sin(TAU * a * 1.5) ** 2 * b ** 3
            z = e * (half * b * q * (1 - 0.09 * free) + 0.02 + 0.03 * b * math.sin(a * 14 + e))
            return x, max(0.012, y + 0.055 * free), z
        return f
    k.sheet(11, 7, side(1), 0.016)
    k.sheet(11, 7, side(-1, 0.0 if v != 3 else 0.55), 0.016)
    if v != 1:
        k.sheet(5, 6, lambda a, b: (-long / 2 + 0.04 + 0.06 * math.sin(a * 6 + b * 3) * b, max(0.012, high * (1 - b) * (1 - 0.0 * a) + 0.0), (-1 + 2 * a) * half * b * 0.98), 0.014)
    k.sheet(4, 6, lambda a, b: (long / 2 - 0.05 + 0.3 * a * b, max(0.012, high * (1 - b)), half * b * (1 - 0.72 * a)), 0.014)
    for e in (-1, 1):
        for x in (-long / 2, long / 2):
            k.rope((x * 1.0, high * 0.45, e * half * 0.62), (x * 1.12, 0.05, e * (half + 0.55)), 0.015, 0.008, 2)
            k.pole((x * 1.13, 0.12, e * (half + 0.6)), (x * 1.1, -0.17, e * (half + 0.48)), 0.018, 0.012, "timber", 0, 4)
        for x in (-long / 6, long / 6):
            k.rope((x, 0.02, e * (half + 0.0)), (x, 0.05, e * (half + 0.09)), 0.0, 0.009, 1)
            k.pole((x + 0.01, 0.11, e * (half + 0.12)), (x, -0.15, e * (half + 0.05)), 0.017, 0.012, "timber", 0, 4)
        k.rope((e * (long / 2 + 0.05), high + 0.03, 0), (e * (long / 2 + 0.95), 0.02, 0.05), 0.0, 0.01, 1)
        k.pole((e * (long / 2 + 0.9), 0.12, 0.05), (e * (long / 2 + 0.98), -0.15, 0.05), 0.018, 0.014, "timber", 0, 4)


@shape("sling", 3, stand="post", who="refugees", breaks="cloth and poles", weight=26, against="wall", cloth=True)
@lean
def sling(k, v):
    w, d, back, front = ((2.3, 1.7, 1.75, 0.95), (3.0, 2.0, 1.95, 0.06), (2.5, 1.5, 1.65, 1.1))[v]
    k.pole((-w / 2 - 0.08, back, 0.05), (w / 2 + 0.1, back + 0.05, 0.05), 0.028, 0.025, "bark", 0.01, 6)
    if v != 1:
        canvas(k, w - 0.12, 0.03, d - 0.08, back + 0.04, front, 0.17, 0.13, 0.17, v + 0.8, 11, 9, 1, 3)
        for e in (-1, 1):
            k.pole((e * w / 2, -0.3, d + 0.01), (e * (w / 2 + 0.05), front + 0.17, d + 0.03), 0.032, 0.027, "bark", 0.01, 6)
            tied(k, (e * (w / 2 - 0.06), front, d - 0.08), (e * (w / 2 + 0.035), front + 0.015, d + 0.02), (e * (w / 2 + 0.14), 0.0, d + 0.52), 0.029, 0.05)
        k.sheet(6, 6, lambda a, b: (-w / 2 + 0.05 + 0.035 * math.sin(a * 9 + 1) * b + 0.05 * b, max(0.012 + 0.05 * math.sin(a * 7) ** 2, (back + (front - back) * a - 0.17 * 0.4 * math.sin(math.pi * a) - 0.012) * (1 - b)), 0.07 + a * (d - 0.2)), 0.014)
        return
    at = (0.02, 0.37, 0.7, 0.98)

    def lie(a, b):
        near = min(abs(a - q) for q in at) / 0.17
        free = min(1.0, near) ** 2 * b ** 4
        y = back + 0.04 + (front - back) * b - 0.13 * math.sin(math.pi * b) * (0.4 + 0.6 * math.sin(math.pi * a)) + 0.022 * math.sin(a * 15 + b * 2) * b * (1 - b) * 3 - 0.03 * math.sin(math.pi * a * 3) ** 2 * (1 - b) ** 5
        return w * (a - 0.5) * (1 - 0.05 * math.sin(math.pi * b)), max(0.014, y - 0.05 * b ** 3) + 0.075 * free, 0.03 + d * b * (1 - 0.07 * free)

    k.sheet(14, 9, lie, 0.016)
    for i, a in enumerate(at):
        s = (0.27, 0.22, 0.3, 0.24)[i]
        p = slab(k.w, s, s * 0.62, s * 0.8, 6)
        k.hull(p + (w * (a - 0.5) * 0.97, 0.02 - p[:, 1].min(), d + 0.0))


@shape("scaffold", 3, stand="post", who="masons", breaks="poles and boards", weight=520, against="wall")
@lean
def scaffold(k, v):
    w, d, lifts = ((2.7, 1.25, 2), (2.7, 1.25, 3), (3.4, 1.3, 1))[v]
    lift = 1.95 if v != 1 else 1.9
    top = lifts * lift
    xs = (-w / 2, w / 2)
    for x in xs:
        for z in (0.12, d):
            k.pole((x, -0.35, z), (x + k.j(0.04), top + 0.95 + k.j(0.2), z + k.j(0.03)), 0.05, 0.036, "bark", 0.004, 5, 2)
    for j in range(1, lifts + 1):
        y = j * lift
        for z in (0.12, d):
            k.pole((-w / 2 - 0.3 + k.j(0.1), y, z + 0.06), (w / 2 + 0.3 + k.j(0.1), y + k.j(0.03), z + 0.06), 0.038, 0.032, "bark", 0.004, 5, 2)
            for x in xs if z > 0.5 else ():
                k.lash((x, y, z + 0.024), 0.088, wide=0.13, sides=4 if lifts > 2 else 6)
        for x in (-w / 2 + 0.08, 0.02, w / 2 - 0.09) if k.near and lifts < 3 else (-w / 2 + 0.08, w / 2 - 0.09):
            k.pole((x, y + 0.079, -0.02), (x, y + 0.079, d + 0.25), 0.034, 0.03, "bark", 0, 5)
        for i in range((4 if lifts < 3 else 3) if k.near else 1):
            q = (4 if lifts < 3 else 3) if k.near else 1
            z = 0.2 + (d - 0.25) * (i + 0.5) / q
            k.board((-w / 2 - 0.25 + k.j(0.12), y + 0.136 + (0.0 if i % 2 else 0.004), z), (w / 2 + 0.25 + k.j(0.12), y + 0.136, z + k.j(0.01)), (d - 0.25) / q * 0.93, 0.036)
        k.pole((-w / 2 - 0.15, y + 1.0, d + 0.055), (w / 2 + 0.15, y + 1.02, d + 0.055), 0.028, 0.025, "bark", 0.004, 5) if j == lifts else None
    k.pole((-w / 2, 0.25, d + 0.08), (w / 2, top - 0.1, d + 0.08), 0.034, 0.03, "bark", 0.004, 5, 2)
    steps(k, (w / 2 - 0.42, 0.0, d + 0.95), (w / 2 - 0.42, lift + 0.95, d + 0.16), 0.4, 0.335)
    if lifts > 1:
        steps(k, (-w / 2 + 0.55, lift + 0.12, d - 0.28), (-w / 2 + 0.55, 2 * lift + 0.85, 0.32), 0.38, 0.36)


@shape("crane", 1, stand="post", who="masons", breaks="beams", weight=1500, cover=0.6)
@lean
def crane(k, v):
    for a, b in (((-1.5, 0.09, 0), (1.5, 0.09, 0)), ((0, 0.13, -1.4), (0, 0.13, 1.4))):
        k.beam(a, b, 0.22, 0.2)
    k.beam((0, 0.05, 0), (0.0, 4.9, 0), 0.27, up=(0, 0, 1), parts=2, taper=0.85)
    for x, z in ((1.15, 0), (-1.15, 0), (0, 1.1), (0, -1.1)):
        k.beam((x, 0.16, z), (x * 0.08, 1.75, z * 0.08), 0.13)
    with k.at(0, 0, 0, turn=0.35):
        k.beam((-1.15, 4.35, 0), (2.7, 5.2, 0), 0.17, 0.2, parts=2, bow=0.02)
        k.beam((0.08, 3.2, 0), (1.75, 4.95, 0), 0.13, 0.14)
        k.beam((-0.95, 4.42, 0), (-0.1, 2.75, 0), 0.1)
        k.lathe([(0.13, -0.04), (0.13, 0.04)], 10, "timber", (2.6, 5.02, 0), (0, 0, 1))
        k.tube([(2.72, 5.02, 0), (2.72, 1.55, 0)], 0.018, 5, "rope")
        k.tube([(2.55, 5.15, 0), (0.5, 4.76, 0.0), (-0.52, 1.62, 0.0)], 0.018, 5, "rope")
        k.stone((2.72, 1.0, 0), (0.66, 0.42, 0.46), 0.3, 0.08)
        for e in (-1, 1):
            k.tube([(2.72, 1.6, 0), (2.72 + e * 0.32, 1.22, e * 0.08), (2.72 + e * 0.33, 0.8, e * 0.08)], 0.014, 4, "rope")
        for e in (-1, 1):
            k.beam((-0.62, 0.9, e * 0.52), (-0.62, 1.62, e * 0.52), 0.1, up=(0, 0, 1))
            k.beam((-0.95, 0.19, e * 0.52), (-0.62, 1.0, e * 0.52), 0.09)
            k.beam((-0.3, 0.19, e * 0.52), (-0.62, 1.0, e * 0.52), 0.09)
            k.beam((-0.62, 1.05, e * 0.52), (0.0, 1.05, e * 0.12), 0.08)
        k.pole((-0.62, 1.48, -0.62), (-0.62, 1.48, 0.62), 0.12, 0.12, "timber", 0, 9)
        for i in range(4):
            a = TAU * i / 4 + 0.4
            k.beam((-0.62, 1.48, 0.68), (-0.62 + math.cos(a) * 0.52, 1.48 + math.sin(a) * 0.52, 0.68), 0.04)


@shape("hoist", 2, stand="post", who="carriers", breaks="beams", weight=300, cover=0.3)
@lean
def hoist(k, v):
    high = (3.3, 2.9)[v]
    if v == 0:
        k.beam((0, -0.4, 0), (0, high, 0), 0.19, up=(0, 0, 1))
        k.beam((-0.35, high - 0.1, 0), (1.45, high, 0), 0.15, 0.17)
        k.beam((0.05, high - 1.0, 0), (0.85, high - 0.1, 0), 0.1)
        for x, z in ((-0.9, 0.0), (0.1, 0.9), (0.1, -0.9)):
            k.beam((x, 0.0, z), (x * 0.1, 1.05, z * 0.1), 0.1)
        end = 1.32
    else:
        for e in (-1, 1):
            k.beam((e * 1.0, -0.4, 0), (e * 0.95, high, 0), 0.15, up=(0, 0, 1))
            k.beam((e * 0.97, high - 0.6, 0), (e * 0.45, high - 0.05, 0), 0.09)
            k.beam((e * 1.0, 0.02, -0.7), (e * 0.98, 1.0, 0), 0.09)
        k.beam((-1.25, high + 0.06, 0), (1.22, high + 0.08, 0), 0.16, 0.17)
        end = 0.1
    k.lathe([(0.11, -0.035), (0.09, 0), (0.11, 0.035)], 10, "timber", (end, high - 0.24, 0), (0, 0, 1))
    k.tube([(end, high - 0.1, 0), (end, high - 0.3, 0)], 0.016, 4, "iron")
    k.tube([(end - 0.1, high - 0.24, 0), (end - 0.1, 1.42 + 0.2 * v, 0)], 0.014, 4, "rope")
    k.tube([(end + 0.1, high - 0.24, 0), (end + 0.18, 0.02, 0.32)], 0.014, 4, "rope")
    if v == 0:
        k.sack((end - 0.1, 0.78, 0), 0.42, 0.66, 0.4, sides=9, rows=6)
    else:
        k.barrel((end - 0.1, 0.92, 0), 0.24, 0.66, sides=10, hoops=3)
        k.tube([(end - 0.1, 1.64, 0), (end - 0.33, 1.4, 0), (end - 0.1, 0.9, 0), (end + 0.13, 1.4, 0)], 0.014, 4, "rope", True)


@shape("shedroof", 3, stand="rest", who="guards", breaks="boards", weight=300, against="wall")
@lean
def shedroof(k, v):
    w, d, back, front = ((2.4, 1.55, 2.6, 2.05), (3.2, 1.55, 2.65, 2.1), (1.9, 1.4, 2.5, 2.05))[v]
    n = 2 if v != 1 else 3
    for i in range(n):
        x = -w / 2 + 0.06 + (w - 0.12) * i / (n - 1)
        k.beam((x, -0.02, d - 0.09), (x + k.j(0.02), front, d - 0.09), 0.11, up=(0, 0, 1))
        k.beam((x, front - 0.42, d - 0.09), (x, front + 0.12, d - 0.55), 0.06, up=(1, 0, 0))
        k.beam((x, 0.0, 0.07), (x, back, 0.05), 0.1, up=(0, 0, 1))
    k.beam((-w / 2 - 0.12, front + 0.05, d - 0.09), (w / 2 + 0.12, front + 0.05, d - 0.09), 0.1, 0.11)
    k.beam((-w / 2, back - 0.02, 0.05), (w / 2, back - 0.02, 0.05), 0.08, 0.12)
    pitch = (front + 0.1 - back - 0.04) / (d - 0.14)
    top = lambda z: back + 0.07 + pitch * (z - 0.05)
    m = max(3, round(w / 0.7) + 1)
    for i in range(m):
        x = -w / 2 + (w * i) / (m - 1)
        k.beam((x, top(0.02) + 0.0, 0.02), (x, top(d + 0.18), d + 0.18), 0.06, 0.08)
    q = 9 if k.near else 1
    b = (w + 0.24) / q
    for i in range(q):
        x = -w / 2 - 0.12 + b * (i + 0.5)
        k.board((x, top(0.0) + 0.055 + 0.004 * (i % 2), 0.0), (x + k.j(0.008), top(d + 0.28) + 0.055, d + 0.28 + k.j(0.04)), b * 0.965, 0.026, (0, 1, 0.3))
        if k.near and i:
            k.board((x - b / 2, top(0.0) + 0.083, 0.0), (x - b / 2, top(d + 0.26) + 0.083, d + 0.26), 0.07, 0.02, (0, 1, 0.3))


@shape("privy", 2, who="anyone", breaks="boards", weight=210, cover=1.9)
@lean
def privy(k, v):
    w, d, h = ((1.05, 1.15, 2.05), (1.8, 1.2, 1.95))[v]
    for a in (-1, 1):
        for b in (-1, 1):
            k.beam((a * (w / 2 - 0.05), 0, b * (d / 2 - 0.05)), (a * (w / 2 - 0.05), h + (0.18 if b > 0 else -0.02), b * (d / 2 - 0.05)), 0.09, up=(0, 0, 1))
    def wall(ax, at, lo, hi, high, skip=()):
        n = max(3, round((hi - lo) / 0.17)) if k.near else 1
        for i in range(n):
            if i in skip:
                continue
            q = lo + (hi - lo) * (i + 0.5) / n
            y1 = high(q) + k.j(0.015)
            if ax == "z":
                k.board((q, 0.05 + k.j(0.02), at), (q + k.j(0.006), y1, at), (hi - lo) / n * 0.955, 0.024, (0, 0, 1))
            else:
                k.board((at, 0.05 + k.j(0.02), q), (at, y1, q + k.j(0.006)), (hi - lo) / n * 0.955, 0.024, (1, 0, 0))
    slope = lambda z: h - 0.02 + (z + d / 2) / d * 0.2
    wall("z", -d / 2, -w / 2, w / 2, lambda q: h - 0.02)
    for e in (-1, 1):
        wall("x", e * w / 2, -d / 2, d / 2, slope)
    if v == 0:
        wall("z", d / 2, -w / 2, -w / 2 + 0.2, lambda q: h + 0.16)
        with k.at(w / 2 - 0.05, 0, d / 2, turn=-0.35):
            for i in range(4 if k.near else 1):
                n = 4 if k.near else 1
                x = -0.72 * (i + 0.5) / n
                k.board((x, 0.1, 0.02), (x, 1.78, 0.02), 0.72 / n * 0.96, 0.026, (0, 0, 1))
            for y in (0.45, 1.45):
                k.beam((-0.7, y, 0.05), (-0.02, y, 0.05), 0.08, 0.03, up=(0, 0, 1))
    else:
        wall("z", d / 2, -0.12, 0.12, lambda q: h + 0.16)
        for x in (-w * 0.28, w * 0.28):
            k.sheet(6, 6, lambda a, b: (x - 0.34 + a * 0.68, h - 0.1 - b * 1.5, d / 2 + 0.03 * math.sin(a * 15) * (0.4 + b)), 0.014)
    k.box((0, 0.42, -d / 2 + 0.27), (w - 0.06, 0.05, 0.48))
    k.box((0, 0.22, -d / 2 + 0.5), (w - 0.06, 0.42, 0.03))
    q = 5 if k.near else 1
    for i in range(q):
        z0, z1 = -d / 2 - 0.14 + (d + 0.3) * i / q, -d / 2 - 0.14 + (d + 0.3) * (i + 1) / q + (0.05 if k.near else 0)
        k.hull([(x + k.j(0.012), slope(z) + 0.04 + t + g, z) for x in (-w / 2 - 0.12, w / 2 + 0.12) for z, g in ((z0, 0.03 if k.near else 0), (z1, 0)) for t in (0, 0.026)], "timber")


@shape("henhut", 2, who="hens", breaks="boards", weight=60, cover=0.9)
@lean
def henhut(k, v):
    w, d, h, y0 = ((1.1, 0.8, 0.6, 0.42), (0.85, 0.75, 0.5, 0.3))[v]
    for a in (-1, 1):
        for b in (-1, 1):
            k.beam((a * (w / 2 - 0.05), 0, b * (d / 2 - 0.05)), (a * (w / 2 - 0.05), y0 + 0.2, b * (d / 2 - 0.05)), 0.07, up=(0, 0, 1))
    k.prism([(-w / 2, y0), (w / 2, y0), (w / 2, y0 + h), (0, y0 + h + 0.32), (-w / 2, y0 + h)], -d / 2, d / 2)
    for e in (-1, 1):
        for i in range(3 if k.near else 1):
            n = 3 if k.near else 1
            L = math.hypot(w / 2, 0.32) + 0.14
            u = np.array([e * w / 2, -0.32]) / math.hypot(w / 2, 0.32)
            p, q = u * L * i / n, u * (L * (i + 1) / n + 0.03)
            k.hull([(a[0], y0 + h + 0.33 + a[1] + t + g, z) for a, g in ((p, 0.0), (q, 0.018)) for t in (0, 0.024) for z in (-d / 2 - 0.1 + k.j(0.02), d / 2 + 0.1 + k.j(0.02))], "timber")
    for i in range(5 if k.near else 0):
        x = -w / 2 + w * (i + 0.5) / 5
        k.board((x, y0, d / 2 + 0.008), (x, y0 + h + 0.06, d / 2 + 0.008), 0.03, 0.02, (0, 0, 1))
    k.box((0.12, y0 + 0.2, d / 2 + 0.015), (0.26, 0.32, 0.03), soft=0.002)
    k.board((0.12, y0 + 0.02, d / 2 + 0.02), (0.18, 0.02, d / 2 + 0.75), 0.2, 0.024)
    for i in range(5 if k.near else 0):
        t = (i + 0.6) / 5
        k.beam((0.03 + 0.05 * t, (y0 + 0.02) * (1 - t) + 0.035, d / 2 + 0.02 + 0.73 * t), (0.21 + 0.05 * t, (y0 + 0.02) * (1 - t) + 0.035, d / 2 + 0.02 + 0.73 * t), 0.022)


@shape("dryrack", 3, who="cooks, tanners", breaks="poles", weight=30, cover=0.3)
@lean
def dryrack(k, v):
    long, high = ((2.2, 1.7), (1.7, 1.5), (2.6, 1.85))[v]
    for x in (-long / 2, long / 2):
        for e in (-1, 1):
            k.pole((x, 0, e * 0.5), (x, high + 0.12, -e * 0.05), 0.032, 0.027, "bark", 0.008, 6)
        k.lash((x, high, 0), 0.055)
    k.pole((-long / 2 - 0.18, high + 0.02, 0), (long / 2 + 0.2, high + 0.03, 0), 0.03, 0.026, "bark", 0.008, 6)
    if v == 0:
        for e in (-1, 1):
            k.pole((-long / 2 - 0.1, high * 0.62, e * 0.22), (long / 2 + 0.1, high * 0.63, e * 0.22), 0.024, 0.02, "bark", 0, 5)
        for i in range(15 if k.near else 0):
            z, y = (0, high) if i < 7 else (0.22 if i < 11 else -0.22, high * 0.62)
            x = -long / 2 + 0.2 + ((i % 7) if i < 7 else (i - 7) % 4 * 1.6 + 0.4 * (i > 10)) * (long - 0.4) / 6.2
            k.hull([(x + a, y - b, z + c) for a, b, c in ((-0.02, 0.0, 0.0), (0.02, 0.0, 0.01), (-0.05, 0.16, 0.012), (0.05, 0.16, -0.012), (0, 0.13, 0.03), (-0.015, 0.33, 0), (0.015, 0.33, 0), (-0.04, 0.4, 0.004), (0.04, 0.4, 0))], "food")
    elif v == 1:
        k.sheet(8, 9, lambda a, b: ((-0.62 + a * 1.24) * (1 - 0.22 * math.sin(math.pi * abs(b * 2 - 1))), high + 0.055 - abs(b - 0.5) * 2 * (0.95 + 0.12 * math.cos(a * 12)), (b - 0.5) * 0.34 + 0.03 * math.sin(a * 6)), 0.02, "leather")
    else:
        k.sheet(7, 9, lambda a, b: (-1.15 + a * 1.0, high + 0.055 - abs(b - 0.5) * 2 * (0.9 + 0.15 * math.sin(a * 9)), (b - 0.5) * 0.3), 0.02, "leather")
        k.sheet(7, 9, lambda a, b: (0.15 + a * 0.95, high + 0.055 - abs(b - 0.45) * 2 * (0.8 + 0.12 * math.sin(a * 11 + 2)), (b - 0.45) * 0.3), 0.02, "leather")


@shape("washing", 3, stand="post", who="refugees, washers", breaks="cloth", weight=18, cloth=True)
@lean
def washing(k, v):
    long, high = ((3.6, 1.95), (2.8, 1.8), (4.6, 2.05))[v]
    for x in (-long / 2, long / 2):
        k.pole((x, -0.4, 0), (x + 0.12 * (1 if x > 0 else -1), high + 0.12, 0.02), 0.038, 0.03, "bark", 0.012, 6)
        k.rope((x * 1.02, high, 0), (x * 1.0 + 0.7 * (1 if x > 0 else -1), 0.02, 0.1), 0, 0.009, 1)
    drop = 0.16
    line = lambda x: high - 0.02 - drop * (1 - (2 * x / long) ** 2)
    n = 9 if k.near else 3 if k.mid else 2
    xs = np.linspace(-long / 2 - 0.05, long / 2 + 0.05, n)
    k.tube([(x, line(x) if abs(x) < long / 2 else high - 0.02, 0) for x in xs], 0.009, 4, "rope")
    things = (((-1.45, 0.75, 0.9), (-0.55, 0.5, 0.55), (0.1, 0.95, 1.05), (1.18, 0.42, 0.7)), ((-1.1, 0.9, 1.0), (0.05, 0.4, 0.5), (0.55, 0.55, 0.75)), ((-1.95, 0.6, 0.7), (-1.2, 1.1, 1.15), (0.1, 0.45, 0.6), (0.7, 0.45, 0.62), (1.3, 0.75, 0.95)))[v]
    for i, (x0, w, h) in enumerate(things):
        k.sheet(7, 6, lambda a, b: (x0 + a * w * (1 - 0.05 * b), line(x0 + a * w) + 0.012 - b * h * (1 + 0.07 * math.sin(a * 7 + i)), 0.035 * math.sin(a * 13 + i * 2) * (0.3 + b) + 0.06 * b * math.sin(i * 2.2)), 0.014)


@shape("oven", 2, who="bakers", breaks="clay", weight=900, hot=True, cover=1.0)
@lean
def oven(k, v):
    r = (0.72, 0.6)[v]
    base = (0.55, 0.38)[v]
    n = 9 if k.near else 6
    for j in range(2 if k.near else 1):
        for i in range(n):
            a = TAU * (i + 0.5 * j) / n
            if j and abs(((a - math.pi / 2 + math.pi) % TAU) - math.pi) < 0.0:
                continue
            h = base / 2 if k.near else base
            k.stone((math.cos(a) * r * 0.9, h * (j + 0.5), math.sin(a) * r * 0.9), (TAU * r * 0.9 / n * 1.06, h * 1.0, 0.36), math.pi / 2 - a, 0.12)
    k.lathe([(0, 0.02), (r * 0.8, 0.02), (r * 0.85, base), (0, base)], 10, "earth")
    k.lathe([(0, base - 0.03), (r, base - 0.03), (r * 1.0, base + 0.16), (r * 0.9, base + 0.38), (r * 0.62, base + 0.6), (r * 0.25, base + 0.7), (0, base + 0.71)], 14, "clay", wobble=0.08)
    with k.at(0, base, 0):
        a = np.linspace(0, math.pi, 7 if k.near else 4)
        k.prism([(math.cos(q) * 0.3, math.sin(q) * 0.4) for q in a], r * 0.55, r + 0.13, "clay")
        k.prism([(math.cos(q) * 0.2, math.sin(q) * 0.29) for q in a], r * 0.5, r + 0.142, "ash")
    k.stone((0, base - 0.05, r + 0.16), (0.85, 0.1, 0.34), 0, 0.08)
    if v == 0:
        k.pole((0.62, 0.0, r + 0.5), (0.5, 1.75, r * 0.7), 0.018, 0.016, "timber", 0, 5)
        with k.at(0.5, 1.7, r * 0.72, tilt=-0.25):
            k.board((0, 0, 0), (0, 0.42, 0), 0.26, 0.018, (0, 0, 1))


@shape("gangway", 2, stand="hang", who="guards", breaks="boards", weight=120)
@lean
def gangway(k, v):
    long, w = ((4.2, 0.75), (3.0, 0.6))[v]
    for e in (-1, 1):
        k.beam((-long / 2, 0.06, e * w * 0.36), (long / 2, 0.06, e * w * 0.36), 0.1, 0.12)
    n = round(long / 0.24) if k.near else 1
    for i in range(n):
        x = -long / 2 + long * (i + 0.5) / n
        k.board((x, 0.135, -w / 2 + k.j(0.02)), (x, 0.135, w / 2 + k.j(0.02)), long / n * 0.94, 0.032)
    for x in (-long * 0.42, 0.0, long * 0.42):
        k.beam((x, 0.05, w * 0.47), (x, 1.05, w * 0.5), 0.05, up=(1, 0, 0))
    k.pole((-long / 2, 1.0, w * 0.5), (long / 2, 1.02, w * 0.5), 0.028, 0.025, "bark", 0.003, 5)


@shape("door", 2, stand="lean", who="carpenters", breaks="boards", weight=60, cover=1.0)
@lean
def door(k, v):
    w, h = ((0.95, 1.95), (1.2, 2.1))[v]
    n = 5 if k.near else 1
    for i in range(n):
        x = -w / 2 + w * (i + 0.5) / n
        k.board((x, 0, 0), (x + k.j(0.004), h + k.j(0.012), 0), w / n * 0.97, 0.04, (0, 0, 1))
    for y in (h * 0.17, h * 0.8):
        k.beam((-w / 2 + 0.04, y, 0.036), (w / 2 - 0.04, y, 0.036), 0.12, 0.034, up=(0, 0, 1))
        if k.near:
            k.beam((-w / 2 - 0.08, y, 0.06), (w * 0.28, y, 0.06), 0.045, 0.012, "iron", (0, 0, 1))
    k.beam((-w / 2 + 0.1, h * 0.2, 0.036), (w / 2 - 0.1, h * 0.77, 0.036), 0.1, 0.03, up=(0, 0, 1))


@shape("bier", 2, who="priests", breaks="poles", weight=20)
@lean
def bier(k, v):
    lift = 0.0 if v == 0 else 0.0
    for e in (-1, 1):
        k.pole((-1.25, 0.2, e * 0.27), (1.25, 0.2, e * 0.28), 0.03, 0.028, "timber", 0.003, 6)
        for x in (-0.75, 0.75):
            k.beam((x, 0, e * 0.27), (x, 0.2, e * 0.27), 0.05, up=(1, 0, 0))
    for i in range(7 if k.near else 2):
        x = -0.85 + i * (1.7 / (6 if k.near else 1))
        k.beam((x, 0.22, -0.29), (x, 0.22, 0.29), 0.06, 0.03)
    if v:
        k.lathe([(0, -0.88), (0.1, -0.86), (0.13, -0.7), (0.1, -0.56), (0.19, -0.4), (0.18, 0.0), (0.13, 0.5), (0.09, 0.72), (0.1, 0.86), (0, 0.88)], 9, "cloth", (0, 0.36, 0), (1, 0, 0), wobble=0.07)


@shape("firepit", 3, who="refugees, guards", breaks="nothing", weight=80, hot=True)
@lean
def firepit(k, v):
    from stores import fire
    fire(k, (0.46, 0.36, 0.55)[v], (9, 7, 11)[v], (6, 5, 9)[v], 0.13)
    if v == 2:
        for e in (-1, 1):
            k.pole((e * 0.8, -0.2, 0), (e * 0.78, 0.8, 0.02), 0.03, 0.026, "bark", 0.02, 5)
            k.pole((e * 0.78, 0.74, 0), (e * 0.86, 0.94, 0.02), 0.02, 0.017, "bark", 0, 5)
        k.pole((-0.98, 0.83, 0), (1.0, 0.82, 0), 0.02, 0.018, "timber", 0, 5)
        k.lathe([(0, -0.32), (0.07, -0.28), (0.12, -0.05), (0.11, 0.18), (0.05, 0.32), (0, 0.34)], 8, "food", (0, 0.81, 0), (1, 0, 0), wobble=0.12)


def pad(k, x0, half, line, hem=0.0, stuff="cloth", thick=0.032, nu=6, seed=0.0):
    z, y = np.array(line).T
    at = np.linspace(0, 1, len(z))

    def lie(a, b):
        e = 2 * b - 1
        q = abs(e)
        side = 2 * a - 1
        low = 1 - hem * abs(side) ** 2.5
        yy = np.interp(q, at, y)
        yy = y[2] + (yy - y[2]) * low if yy < y[2] else yy
        return x0 + half * side * (1 - 0.05 * q) + 0.008 * math.sin(b * 9 + seed), yy + 0.006 * math.sin(a * 8 + seed), math.copysign(1, e) * (np.interp(q, at, z) + 0.012 * q * math.sin(a * 11 + seed + e)) if q > 1e-6 else 0.0

    k.sheet(nu, 2 * len(z) - 1, lie, thick, stuff)


@shape("saddles", 1, who="grooms", breaks="poles", weight=70)
@lean
def saddles(k, v):
    for x in (-0.92, 0.93):
        for e in (-1, 1):
            k.beam((x + 0.015 * e, 0, e * 0.275), (x - 0.01 * e, 0.69, e * 0.06), 0.062, 0.052)
        k.beam((x, 0.65, -0.18), (x, 0.655, 0.18), 0.055, 0.07)
        k.beam((x + 0.03, 0.235, -0.24), (x + 0.03, 0.24, 0.24), 0.035, 0.055)
    for e in (-1, 1):
        k.pole((-1.0, 0.72, e * 0.112), (1.01, 0.722, e * 0.108), 0.036, 0.031, "bark", 0.003, 6)
    k.beam((-0.95, 0.292, 0.01), (1.0, 0.295, -0.01), 0.045, 0.055)
    line = [(0.0, 0.782), (0.11, 0.778), (0.16, 0.735), (0.225, 0.63), (0.285, 0.5), (0.3, 0.4)]
    for x0, s in ((-0.585, 0.0), (0.6, 2.0)):
        pad(k, x0, 0.255, line, 0.12, "cloth", 0.034, 5, s)
        for e in (-1, 1):
            k.board((x0 - 0.24, 0.689, e * 0.24), (x0 + 0.245, 0.686 + 0.003 * s, e * 0.241), 0.15, 0.022, (0, 0.535, e * 0.845))
            for x in (x0 - 0.155, x0 + 0.15):
                k.beam((x + 0.0262 * e, 0.695, e * 0.3), (x + 0.0262 * e, 1.06 + 0.02 * math.sin(x * 9 + e), e * -0.075), 0.034, 0.05, up=(1, 0, 0))
        if k.near:
            e = 1 if s else -1
            k.tube([(x0 + 0.02, 0.62, e * 0.268), (x0 + 0.03, 0.47, e * 0.328), (x0 + 0.045, 0.28, e * 0.318), (x0 + 0.075, 0.17, e * 0.3)], 0.013, 3, "leather")
    k.board((0.44, 0.985, 0.03), (0.79, 0.97, -0.035), 0.04, 0.012, stuff="leather", bow=-0.05)
    seat = [(0.0, 0.79), (0.11, 0.785), (0.165, 0.735), (0.24, 0.61), (0.295, 0.45), (0.31, 0.31)]
    x0 = 0.01
    pad(k, x0, 0.275, seat, 0.42, "leather", 0.02, 6, 1.0)
    k.hull([(x0 + a, y, z) for a, y, z in ((-0.17, 0.806, -0.105), (-0.17, 0.806, 0.105), (0.16, 0.806, -0.105), (0.16, 0.806, 0.105), (-0.16, 0.85, -0.08), (-0.16, 0.85, 0.08), (0.0, 0.825, -0.1), (0.0, 0.825, 0.1), (0.15, 0.86, -0.09), (0.15, 0.86, 0.09))], "leather")
    for x, tip, wide, high in ((x0 - 0.215, -0.05, 0.155, 1.0), (x0 + 0.2, 0.075, 0.205, 0.985)):
        e = np.linspace(0, math.pi, 8 if k.near else 4)
        arc = [(x + tip * ((0.74 + (high - 0.74) * math.sin(q)) - 0.74) / 0.26, 0.74 + (high - 0.74) * math.sin(q) ** 0.8, math.cos(q) * wide) for q in e]
        k.hull([(a + t, b, c) for a, b, c in arc for t in (-0.02, 0.02)], "timber")
    if k.near:
        for e in (-1, 1):
            k.board((x0 - 0.03, 0.72, e * 0.198), (x0 - 0.028, 0.42, e * 0.326), 0.034, 0.008, (0, 0.4, e), "leather")
            a = np.array([0.35, 1.0, 1.57, 2.14, 2.79, 3.9, 5.5])
            k.tube(np.c_[x0 - 0.028 + np.cos(a) * 0.066, np.maximum(0.345 + np.sin(a) * 0.085, 0.29), 0 * a + e * 0.332], 0.0085, 4, "iron", True)
