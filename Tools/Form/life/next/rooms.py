import math
import numpy as np
from kit import *
from timber import lean


@shape("bed", 3, who="household, guards", breaks="boards", weight=60, cover=0.4)
@lean
def bed(k, v):
    long, w = ((2.0, 0.95), (2.05, 1.4), (1.9, 0.85))[v]
    tall = (0.7, 1.15, 0.0)[v] if v < 2 else 1.75
    levels = (0.36,) if v < 2 else (0.34, 1.15)
    for a in (-1, 1):
        for b in (-1, 1):
            k.beam((a * long / 2, 0, b * w / 2), (a * long / 2, tall if v == 2 or a < 0 else 0.62, b * w / 2), 0.08, up=(1, 0, 0))
    for y in levels:
        for b in (-1, 1):
            k.beam((-long / 2, y, b * w / 2), (long / 2, y, b * w / 2), 0.04, 0.16)
        for a in (-1, 1):
            k.beam((a * long / 2, y, -w / 2), (a * long / 2, y, w / 2), 0.04, 0.16)
        k.box((0, y - 0.03, 0), (long - 0.04, 0.03, w - 0.04))
        k.sheet(9 if v < 2 else 5, 6 if v < 2 else 4, lambda a, b: ((a - 0.5) * (long - 0.1), y + 0.11 + 0.03 * math.sin(a * 9 + b * 4) + 0.02 * math.sin(b * 11), (b - 0.5) * (w - 0.08)), 0.15, "straw")
        k.sheet(8 if v < 2 else 6, 7 if v < 2 else 6, lambda a, b: (-long * 0.12 + a * long * 0.6, y + 0.215 + 0.03 * math.sin(a * 7 + b * 5 + v) - 0.18 * max(0, abs(b - 0.5) * 2 - 0.86) / 0.14, (b - 0.5) * (w + 0.13)), 0.03)
        k.lathe([(0, -w * 0.32), (0.09, -w * 0.3), (0.1, 0), (0.09, w * 0.3), (0, w * 0.32)], 8, "cloth", (-long / 2 + 0.2, y + 0.24, 0), (0, 0, 1), 0.7, 0.1)
    if v < 2:
        k.board((-long / 2, 0.36 + (tall - 0.36) / 2 + 0.02, -w / 2), (-long / 2, 0.36 + (tall - 0.36) / 2 + 0.02, w / 2), tall - 0.42, 0.03, (1, 0, 0))


@shape("pallet", 4, who="refugees, guards", breaks="straw", weight=12)
@lean
def pallet(k, v):
    long, w = ((1.85, 0.72), (1.8, 0.66), (1.9, 0.8), (1.4, 0.55))[v]
    k.sheet(9, 6, lambda a, b: ((a - 0.5) * long, 0.055 + 0.022 * math.sin(a * 8 + v) * math.sin(b * 6) - 0.02 * (abs(b - 0.5) * 2) ** 4, (b - 0.5) * w * (1 - 0.06 * math.sin(a * 5))), 0.1, "straw")
    if v != 2:
        s = (-0.05, 0.12, 0, 0.0)[v]
        k.sheet(9, 8, lambda a, b: (s * long + (a - 0.38) * long * 0.7, 0.13 + 0.05 * math.sin(a * 9 + b * 3 + v) * math.sin(b * 7 + v) + 0.03 - 0.1 * max(0, abs(b - 0.5) * 2 - 0.8) / 0.2, (b - 0.5 + 0.08 * math.sin(a * 4)) * w * 1.12), 0.028)
    else:
        k.lathe([(0, -0.36), (0.11, -0.34), (0.13, 0), (0.11, 0.34), (0, 0.36)], 8, "cloth", (0.6, 0.2, 0), (0.1, 0, 1), wobble=0.1)
    k.sack((-long * 0.4, 0.07, 0.02), 0.3, 0.42, 0.05, "lie", sides=8, rows=5)


@shape("shelf", 3, who="cooks, household", breaks="boards", weight=45, cover=1.4)
@lean
def shelf(k, v):
    w, h, d = ((1.3, 1.75, 0.36), (0.95, 1.5, 0.32), (1.8, 1.9, 0.42))[v]
    for e in (-1, 1):
        k.board((e * w / 2, 0, 0), (e * w / 2, h, 0), d, 0.04, (1, 0, 0))
    ys = np.linspace(0.18, h - 0.06, (4, 3, 4)[v])
    for y in ys:
        k.board((-w / 2, y, 0), (w / 2, y + k.j(0.012), 0), d * 0.97, 0.032, bow=-0.006)
    k.beam((-w / 2, h * 0.9, -d / 2 + 0.02), (w / 2, h * 0.3, -d / 2 + 0.02), 0.05, 0.03, up=(0, 0, 1))
    if k.near:
        for i, y in enumerate(ys[:-1]):
            x = -w / 2 + 0.16
            j = 0
            while x < w / 2 - 0.12:
                r = 0.06 + 0.045 * ((i * 0.37 + j * 0.618 + v * 0.3) % 1)
                g = (i + j + v) % 4
                if g == 0:
                    k.lathe([(0, 0), (r * 0.7, 0), (r, r), (r * 0.6, r * 1.9), (r * 0.65, r * 2.2), (0, r * 2.1)], 7, "clay", (x, y + 0.016, 0.02))
                elif g == 1:
                    k.lathe([(0, 0), (r * 0.7, 0), (r * 1.1, r * 0.8), (0, r * 0.9)], 8, "timber", (x, y + 0.016, 0))
                elif g == 2:
                    k.box((x, y + 0.016 + r * 0.8, 0), (r * 2, r * 1.6, 0.22), "timber", k.j(0.1))
                x += r * 2.3 + (0.05 if (j + i) % 3 else 0.2)
                j += 1


@shape("loom", 1, who="weavers", breaks="splinters", weight=50, cover=0.8)
@lean
def loom(k, v):
    for e in (-1, 1):
        k.beam((e * 0.75, 0, 0.2), (e * 0.72, 1.9, -0.18), 0.08, up=(1, 0, 0))
        k.beam((e * 0.74, 0, -0.5), (e * 0.73, 1.2, -0.05), 0.06, up=(1, 0, 0))
    k.pole((-0.86, 1.84, -0.15), (0.86, 1.84, -0.15), 0.045, 0.045, "timber", 0, 8)
    k.pole((-0.82, 0.95, 0.06), (0.82, 0.95, 0.06), 0.022, 0.022, "timber", 0, 6)
    k.sheet(6, 5, lambda a, b: (-0.58 + a * 1.16, 1.84 - b * 0.7, -0.09 + b * 0.16), 0.016)
    for i in range(13 if k.near else 0):
        x = -0.55 + i * 0.092
        k.tube([(x, 1.16, 0.06), (x, 0.36, 0.2)], 0.005, 3, "rope")
        k.lathe([(0.03, -0.035), (0.034, 0), (0.03, 0.035)], 6, "clay", (x, 0.33, 0.2), (1, 0, 0))


@shape("candles", 2, who="priests", breaks="nothing", weight=14)
@lean
def candles(k, v):
    if v == 0:
        k.lathe([(0.17, 0), (0.15, 0.04), (0.03, 0.09), (0.022, 0.5), (0.034, 0.53), (0.02, 0.58), (0.022, 1.2), (0.09, 1.25), (0.09, 1.27), (0, 1.27)], 9, "iron")
        k.lathe([(0.03, 0), (0.027, 0.2), (0, 0.23)], 7, "wax", (0, 1.26, 0))
    else:
        k.beam((-0.55, 0.03, 0), (0.55, 0.03, 0), 0.2, 0.06)
        for e in (-1, 1):
            k.beam((e * 0.45, 0.03, 0), (e * 0.45, 0.85, 0), 0.04, up=(1, 0, 0))
        k.beam((-0.56, 0.87, 0), (0.56, 0.87, 0), 0.13, 0.04)
        for i in range(6 if k.near else 0):
            k.lathe([(0.022, 0), (0.02, 0.07 + 0.09 * ((i * 0.618) % 1)), (0, 0.1 + 0.09 * ((i * 0.618) % 1))], 6, "wax", (-0.47 + i * 0.187, 0.885, 0.01 * (i % 2)))


@shape("hearthtools", 1, stand="lean", who="cooks", breaks="nothing", weight=9)
@lean
def hearthtools(k, v):
    for i, h in enumerate((1.05, 0.9, 1.15)):
        x = (i - 1) * 0.12
        k.pole((x, 0.0, 0), (x + 0.01, h, 0), 0.01, 0.01, "iron", 0, 5)
        if i == 0:
            k.box((x, 0.06, 0.0), (0.14, 0.13, 0.012), "iron", soft=0.001)
        elif i == 1:
            k.beam((x, 0.03, 0), (x + 0.07, 0.03, 0), 0.02, stuff="iron")
        else:
            k.lathe([(0, -0.01), (0.075, -0.008), (0.08, 0.01), (0, 0.012)], 9, "iron", (x, 0.07, 0.01), (0, 0, 1))


@shape("chair", 2, who="household", breaks="splinters", weight=12, cover=0.4)
@lean
def chair(k, v):
    w = (0.5, 0.62)[v]
    k.box((0, 0.44, 0), (w, 0.045, 0.46))
    for a in (-1, 1):
        k.beam((a * (w / 2 - 0.04), 0, 0.19), (a * (w / 2 - 0.04), 0.44 if v == 0 else 0.7, 0.19), 0.055, up=(0, 0, 1))
        k.beam((a * (w / 2 - 0.04), 0, -0.2), (a * (w / 2 - 0.05), 1.08, -0.27), 0.055, up=(0, 0, 1))
        k.beam((a * (w / 2 - 0.04), 0.16, 0.19), (a * (w / 2 - 0.04), 0.16, -0.2), 0.03, 0.04)
        if v:
            k.beam((a * (w / 2 - 0.04), 0.7, 0.24), (a * (w / 2 - 0.045), 0.72, -0.24), 0.06, 0.04)
    for y in (0.66, 0.84, 1.0):
        k.board((-w / 2 + 0.05, y, -0.235 - (y - 0.6) * 0.07), (w / 2 - 0.05, y, -0.235 - (y - 0.6) * 0.07), 0.1, 0.022, (0, 0.05, 1))


@shape("lectern", 1, who="priests", breaks="boards", weight=25)
@lean
def lectern(k, v):
    k.box((0, 0.04, 0), (0.42, 0.08, 0.4))
    k.beam((0, 0.05, 0), (0, 1.05, 0), 0.09, up=(0, 0, 1))
    with k.at(0, 1.12, 0, tilt=0.55):
        k.box((0, 0, 0), (0.55, 0.035, 0.42))
        k.box((0, 0.03, 0.2), (0.55, 0.05, 0.025))
        for e in (-1, 1):
            k.hull([(e * 0.0, 0.02, -0.15), (e * 0.0, 0.02, 0.17), (e * 0.19, 0.02, -0.15), (e * 0.19, 0.02, 0.17), (e * 0.02, 0.055, -0.15), (e * 0.02, 0.055, 0.17), (e * 0.1, 0.06, -0.15), (e * 0.1, 0.06, 0.17), (e * 0.185, 0.04, -0.15), (e * 0.185, 0.04, 0.17)], "paper")
