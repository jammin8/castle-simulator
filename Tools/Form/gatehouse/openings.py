import re
from gateparts import *

RULES = [
    (r"gate/0/fill/leaf/(.*)", r"0/pintle/\1"), (r"gate/0/fill/(.*)", r"17/\1"), (r"gate/0/(leaf|bar|inner)/(.*)", r"0/\1/\2"),
    (r"gate/1/(leaf|bar)/(.*)", r"1/\1/\2"), (r"gate/1/grille/(.*)", r"11/grille/\1"), (r"gate/1/(drum.*|rope/.*)", r"11/\1"), (r"gate/1/inner/bar/(.*)", r"18/bar/\1"), (r"gate/1/inner/(.*)", r"18/leaf/\1"), (r"gate/1/bay/(.*)", r"23/\1"),
    (r"gate/2/leaf/left/wicket/(.*)", r"10/leaf/\1"), (r"gate/2/deck/(.*)", r"24/\1"), (r"gate/2/(leaf|bar|inner)/(.*)", r"2/\1/\2"),
    (r"gate/4/bridge/(.*)", r"13/\1"), (r"gate/4/grille/(.*)", r"12/grille/\1"), (r"gate/4/(drum.*|rope/.*)", r"12/\1"), (r"gate/4/inner/bar/(.*)", r"19/bar/\1"), (r"gate/4/inner/(.*)", r"19/leaf/\1"),
    (r"gate/court-west/(.*)", r"20/\1"), (r"gate/court-east/(.*)", r"21/\1"),
    (r"gate/arch/beam/(.*)", r"32/beam/\1"),
    (r"gate/([3-9])/(leaf|bar|inner|innerbar|head)/(.*)", r"\1/\2/\3"),
]


def rename(w, first):
    for q in w.copies[first:]:
        for rule, to in RULES:
            m = re.fullmatch(rule, q["name"])
            if m:
                q["name"] = "opening/" + m.expand(to)
                break


def stand(g, number, role, spots, y, face):
    for k, (s, d) in enumerate(spots, 1):
        h = y(d) if callable(y) else y
        g.place("stand", f"{number}/{role}_{k}", s, h, d, face, (0.8, 1.9))


def across_(n, d, step=0.86, middle=0.0): return [(middle + (k - (n - 1) / 2) * step, d) for k in range(n)]


def both(g, number, n, out, back, y=0.0, step=0.86, middle=0.0):
    stand(g, number, "outside", across_(n, out, step, middle), y, (0, -1))
    stand(g, number, "inside", across_(n, back, step, middle), y, (0, 1))


def places(w):
    from gatehouse import west, crown, east, north, posterns, keepdoors
    g = Gate(w, 0)
    both(g, 0, 3, 3.1, 1.0, west.ROAD, 0.8)
    stand(g, 17, "outside", across_(4, 4.3, 0.86), west.ROAD, (0, -1))
    g = Gate(w, 1)
    both(g, 1, 7, 1.95, -0.75, crown.ROAD, middle=-0.3)
    stand(g, 11, "drum", [(s, d) for d in (-0.3, -1.62) for s in (-2.2, -0.75, 0.75, 2.2)], crown.FLOOR, (0, 1))
    stand(g, 11, "rope", [(3.0, 0.15)], crown.FLOOR, (0, 1))
    stand(g, 11, "door", [(-5.8, -3.55), (-4.95, -3.55)], 6.8, (-1, 0))
    both(g, 18, 7, -4.55, -6.6, crown.ROAD, middle=crown.TURN - 0.3)
    g = Gate(w, 2)
    both(g, 2, 3, 2.55, 0.85, east.ROAD, 0.8, -0.2)
    both(g, 10, 2, 2.55, 0.85, east.ROAD, 0.8, -0.72)
    g = Gate(w, 4)
    both(g, 4, 5, 1.85, -0.6, north.ROAD, 0.82, -0.15)
    stand(g, 12, "drum", [(s, d) for d in (-0.02, -1.24) for s in (-1.25, -0.42, 0.42, 1.25)], g.walk, (0, 1))
    stand(g, 12, "rope", [(-2.85, -0.62)], g.walk, (0, 1))
    stand(g, 12, "door", [(2.35, -1.62), (1.5, -1.62)], g.walk, (1, 0))
    both(g, 19, 5, -1.9, -3.95, north.ROAD, 0.82, -0.15)
    stand(g, 13, "castle", across_(4, 7.4, 0.84), north.ROAD, (0, 1))
    stand(g, 13, "far", across_(4, 13.8, 0.84), north.ROAD, (0, -1))
    file = lambda g, number, role, ds, y, face, s=0.0: stand(g, number, role, [(s, d) for d in ds], y, face)
    g = Gate(w, 3)
    file(g, 3, "outside", (1.6, 2.72), lambda d: posterns.SHELF if d > posterns.LIP else 0.0, (0, -1))
    file(g, 3, "inside", (-0.15, -1.0), -0.03, (0, 1))
    g = Gate(w, 5)
    file(g, 5, "outside", (2.3, 3.2), lambda d: -0.03 if d < 2.6 else -0.09, (0, -1), posterns.LANE)
    file(g, 5, "inside", (0.95, 0.05), 0.05, (0, 1), posterns.LANE)
    from gatehouse import eastlane
    both(Gate(w, 6), 6, 7, 1.0, -0.75, 0.0, 0.8)
    if eastlane.ready():
        both(eastlane.frame(w), 7, 3, 1.95, -0.75, 0.05, 0.86)
        g = eastlane.oldgate(w)
        stand(g, 32, "inside", across_(3, -1.25, 0.86), 0.0, (0, 1))
        stand(g, 32, "outside", across_(3, 1.1, 0.86), 0.0, (0, -1))
    else: both(Gate(w, 7), 7, 7, 1.0, -0.75, 0.0, 0.8)
    both(Gate(w, 8), 8, 4, 2.75, 0.6, 0.0, 0.8)
    g = Gate(w, 9)
    file(g, 9, "outside", (2.3, 3.1), keepdoors.RAISE - 0.05, (0, -1))
    file(g, 9, "inside", (0.1, -0.8), keepdoors.RAISE, (0, 1))
