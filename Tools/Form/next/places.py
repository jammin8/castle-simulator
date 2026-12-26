import math
import numpy as np
import hollow as H
import river as R
from wildmoss import moss
from wildkit import *
from wildfall import *
from wildwater import *
from wildcave import *
from wildslot import *

JOBS = {"stair": stair, "hall": hall, "secret": secret, "sally": sally, "drift": drift, "lockstone": lockstone, "squint": squint, "chimneys": chimneys, "shelters": shelters, "cracks": cracks, "slip": slip, "moss": moss, "tumble": tumble, "force": force, "wedge": wedge, "water-gorge": lambda w: water(w, "gorge"), "water-cleave": lambda w: water(w, "cleave"), "water-pinch": lambda w: water(w, "pinch"), "water-west": lambda w: [water(w, t) for t in ("westfall", "burnfall", "thread")], "water-lantern": lambda w: [water(w, t) for t in ("lantern", "upper")], "water-bar": lambda w: water(w, "bar"), "water-rill": lambda w: water(w, "rill"), "water-alders": lambda w: [water(w, t) for t in ("alders", "bridge foot")], "water-meadow": lambda w: water(w, "meadow"), "water-camp": lambda w: water(w, "camp")}

def after(w):
    box = [i["solid"].bounding_box() for i in w.items]
    for i, b in zip(w.items, box):
        if not i["piece"].endswith(" rim"): continue
        near = [j["solid"] for j, c in zip(w.items, box) if j["op"] == "cut" and not j["piece"].endswith(" bed") and j["piece"] + " rim" != i["piece"] and j["piece"] + " bank rim" != i["piece"] and j["piece"] + " bed rim" != i["piece"] and all(b[k] < c[k + 3] and c[k] < b[k + 3] for k in range(3))]
        if near: i["solid"] = i["solid"] - H.Manifold.batch_boolean(near, H.OpType.Add)

def build(w, only=None):
    first = len(w.items)
    for name, job in JOBS.items():
        if only is None or name in only: job(w)
    if only is None: rest = w.items[:first]; w.items[:first] = []; after(w); w.items[:0] = rest
