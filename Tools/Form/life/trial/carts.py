import math
import numpy as np
from kit import *
from timber import lean


def body(k, long=1.9, wide=1.02, sides=0.42, floor=4, back=True, front=True):
    n = floor if k.near else 1
    for i in range(n):
        w = wide / n
        x = -wide / 2 + w * (i + 0.5)
        k.board((x, 0.035, -long / 2 + k.j(0.02)), (x + k.j(0.005), 0.035, long / 2 + k.j(0.02)), w * 0.96, 0.03)
    for x in (-wide * 0.36, wide * 0.36):
        k.beam((x, -0.03, -long / 2), (x, -0.03, long / 2), 0.08, 0.1)
    for e in (-1, 1):
        for z in (-long * 0.46, long * 0.02, long * 0.46) if k.near else (-long * 0.46, long * 0.46):
            k.beam((e * wide / 2, -0.06, z), (e * (wide / 2 + 0.05), sides + 0.06, z), 0.05, 0.055, up=(0, 0, 1))
        for h in ((0.15, 0.36) if k.near else (0.25,)):
            if h < sides + 0.04:
                k.board((e * (wide / 2 - 0.041 + h * 0.1), h + 0.02, -long / 2), (e * (wide / 2 - 0.041 + h * 0.1), h + 0.02 + k.j(0.01), long / 2), 0.18 if k.near else sides * 0.8, 0.024, (1, 0, 0))
    for q, z in ((front, long / 2 - 0.02), (back, -long / 2 + 0.02)):
        if q:
            for h in ((0.23,) if k.near else (0.22,)):
                k.board((-wide / 2 + 0.038, h, z), (wide / 2 - 0.038, h, z), 0.3 if k.near else 0.3, 0.024, (0, 0, 1))


def shafts(k, wide=0.76, start=0.6, end=2.55, y=-0.03):
    for e in (-1, 1):
        k.pole((e * wide / 2, y, start), (e * (wide / 2 - 0.03), y + 0.05, end), 0.042, 0.032, "timber", 0.008, 6)


def wheels(k, r=0.6, wide=0.74, z=0.0, y=0.0, only=(-1, 1), spokes=7, size=14):
    k.beam((-wide - 0.1, y, z), (wide + 0.1, y, z), 0.085)
    for e in only:
        k.wheel((e * wide, y, z), r, 0.075, (1, 0, 0), spokes, 0.3 * e, False, size)


def load(k, what, long=1.6, wide=0.9, y=0.05):
    if what == "hay":
        k.heap(wide * 0.6, long * 0.53, 0.56, "straw", (0, y + 0.43, 0), 13, 4, 0.2, 2.4, 0.0)
        k.strew(9, 0.45)
    elif what == "sacks":
        for x, yy, z, a in ((-0.24, 0, -0.42, 0.1), (0.23, 0, -0.4, -0.06), (-0.22, 0, 0.4, 0.04), (0.02, 0.19, -0.1, 0.2)):
            k.sack((x, y + yy, z), 0.44, 0.74, a, "lie", sides=7, rows=5)
    elif what == "stone":
        for i in range(7 if k.near else 3):
            k.stone((k.j(0.28), y + 0.13 + 0.05 * (i % 2), -0.55 + i * 0.18), (0.36, 0.24, 0.26), k.j(1.0))
    elif what == "goods":
        k.box((-0.18, y + 0.2, -0.45), (0.55, 0.38, 0.6), turn=0.1)
        k.barrel((0.25, y, 0.15), 0.22, 0.6, sides=10, hoops=3)
        k.sack((-0.2, y, 0.35), 0.4, 0.62, 0.6, "slump")
        k.basket((0.22, y, 0.62), 0.19, 0.24, sides=9, ears=False)
        k.lathe([(0, -0.45), (0.12, -0.43), (0.14, 0), (0.12, 0.43), (0, 0.45)], 8, "cloth", (-0.18, y + 0.52, -0.45), (0, 0.1, 1), wobble=0.12)


@shape("cart", 4, who="carters", breaks="boards, a wheel", weight=280)
@lean
def cart(k, v):
    r = 0.6
    if v == 0:
        with k.at(0, r, 0, tilt=0.21):
            with k.at(0, 0.1, 0.05):
                body(k)
                shafts(k)
            wheels(k, r)
    elif v == 1:
        with k.at(0, r, 0, tilt=-0.56):
            with k.at(0, 0.1, 0.1):
                body(k, 1.95, back=False)
                shafts(k, end=2.7)
            wheels(k, r)
    elif v == 2:
        with k.at(0, r, 0, tilt=0.215):
            with k.at(0, 0.1, 0.0):
                body(k, floor=1)
                shafts(k)
                load(k, "sacks")
            wheels(k, r)
    else:
        with k.at(0, r, 0, tilt=0.02):
            with k.at(0, 0.1, 0.0):
                body(k, front=False)
                shafts(k)
                load(k, "goods")
            wheels(k, r)
        k.pole((0.25, 0, 1.5), (0.3, 0.62, 1.42), 0.035, 0.03, "bark", 0, 6)
        k.pole((-0.3, 0, 1.95), (-0.31, 0.63, 1.86), 0.033, 0.03, "bark", 0, 6)


@shape("wagon", 2, who="carters", breaks="boards, wheels", weight=620)
@lean
def wagon(k, v):
    r = 0.5
    with k.at(0, r + 0.16, 0):
        body(k, 2.9, 1.15, 0.46, floor=1)
        load(k, ("hay", "goods")[v], 2.7, 1.12)
    wheels(k, r + 0.06, 0.78, -0.95, r + 0.04, spokes=5, size=11)
    wheels(k, r, 0.76, 1.0, r, spokes=5, size=11)
    k.beam((0, r + 0.02, -1.0), (0, r, 1.15), 0.09)
    k.pole((0, r - 0.02, 1.05), (0.25, 0.05, 3.1), 0.045, 0.036, "timber", 0.01, 6)


@shape("cart_broken", 3, who="wheelwright", breaks="boards", weight=240, cover=0.9)
@lean
def cart_broken(k, v):
    r = 0.6
    if v == 0:
        lean = math.asin((r - 0.05) / (2 * 0.8))
        with k.at(0.0, r * 0.55, 0, tilt=0.12, roll=0.36):
            with k.at(0, 0.1, 0.05):
                body(k, front=False)
                shafts(k, end=2.3)
            wheels(k, r, only=(1,))
        k.wheel((-1.35, 0.045, 0.45), r, 0.075, (0.05, 1, 0.03), 8, 0.4, False, 14, (3,))
    elif v == 1:
        with k.at(0, 0.66, 0, roll=1.5):
            body(k, 1.95)
            shafts(k, end=2.6)
            with k.at(0, -0.12, 0):
                wheels(k, r, only=(-1, 1))
    else:
        with k.at(0, 0.5, 0, roll=math.pi - 0.0, tilt=0.12):
            body(k, 1.9, sides=0.42)
            shafts(k, end=2.4)
            with k.at(0, -0.12, 0.0):
                k.beam((-0.85, 0, 0), (0.85, 0, 0), 0.085)
                k.wheel((0.74, 0, 0), r, 0.075, (1, 0, 0), 8, 0.2, False, 14, (1, 2))


@shape("barrow", 3, who="builders, grooms", breaks="boards", weight=32)
@lean
def barrow(k, v):
    tip = 0.12
    k.wheel((0, 0.2, 0.62), 0.2, 0.05, (1, 0, 0), 5, 0.2, False, 12, hub=0.36)
    k.beam((-0.13, 0.2, 0.62), (0.13, 0.2, 0.62), 0.035)
    for e in (-1, 1):
        k.pole((e * 0.1, 0.2, 0.66), (e * 0.29, 0.5, -0.95), 0.026, 0.023, "timber", 0, 6)
        k.beam((e * 0.2, 0.0, -0.36), (e * 0.225, 0.42, -0.28), 0.045, up=(0, 0, 1))
    if v < 2:
        with k.at(0, 0.36, 0.05, tilt=0.185):
            k.board((0, 0, -0.36), (0, 0, 0.36), 0.5, 0.026)
            for e in (-1, 1):
                k.board((e * 0.27, 0.12, -0.38), (e * 0.24, 0.12, 0.38), 0.25, 0.022, (1, 0.25 * e, 0))
                k.board((-0.27, 0.12, e * 0.38), (0.27, 0.12, e * 0.38), 0.25, 0.022, (0, 0, 1))
            if v == 1:
                k.heap(0.23, 0.34, 0.2, "earth", (0, 0.12, 0), 10, 3, 0.2, sink=0.1)
                k.strew(9, 0.24)
    else:
        with k.at(0, 0.38, 0.0, tilt=0.185):
            for z in (-0.32, -0.16, 0.0, 0.16, 0.32):
                k.board((-0.26, 0, z), (0.26, 0, z + k.j(0.01)), 0.13, 0.024)
            k.stone((-0.08, 0.13, -0.05), (0.38, 0.24, 0.3), 0.2)
            k.stone((0.12, 0.1, 0.25), (0.24, 0.18, 0.2), 0.6)


@shape("sledge", 2, who="builders", breaks="boards", weight=60)
@lean
def sledge(k, v):
    for e in (-1, 1):
        k.tube([(e * 0.34, 0.055, -0.85), (e * 0.34, 0.05, 0.0), (e * 0.34, 0.06, 0.65), (e * 0.34, 0.17, 0.92), (e * 0.34, 0.34, 1.05)], 0.055, 5, "timber")
        for z in (-0.6, 0.0, 0.55):
            k.box((e * 0.34, 0.16, z), (0.06, 0.16, 0.08))
    for i in range(7 if k.near else 2):
        z = -0.75 + i * 0.235 if k.near else -0.4 + i * 0.8
        k.board((-0.45, 0.26, z), (0.46, 0.26, z + k.j(0.02)), 0.16 if k.near else 0.7, 0.032)
    k.pole((-0.37, 0.3, 1.03), (0.37, 0.31, 1.03), 0.024, 0.022, "timber", 0, 5)
    if v:
        k.stone((0.02, 0.45, -0.2), (0.62, 0.36, 0.5), 0.06)
        k.stone((-0.05, 0.4, 0.38), (0.4, 0.26, 0.36), -0.3)
    else:
        k.rope((0.3, 0.3, 1.05), (0.1, 0.02, 1.75), 0.05)


@shape("wheel", 2, stand="lean", who="wheelwright", breaks="spokes", weight=38)
@lean
def wheel(k, v):
    r = (0.6, 0.48)[v]
    k.wheel((0, r, 0), r, 0.075, (0, 0, 1), (10, 8)[v], 0.2, v == 0, 18)
