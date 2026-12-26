import numpy as np
from people import *

SKINS = {
    "young": "makehuman_system_assets/skins/young_caucasian_male/young_lightskinned_male_diffuse.png",
    "middle": "makehuman_system_assets/skins/middleage_caucasian_male/middleage_lightskinned_male_diffuse.png",
    "old": "makehuman_system_assets/skins/old_caucasian_male/old_lightskinned_male_diffuse.png",
    "dark": "makehuman_system_assets/skins/middleage_african_male/middleage_darkskinned_male_diffuse.png",
    "east": "makehuman_system_assets/skins/middleage_asian_male/middleage_lightskinned_male_diffuse2.png",
    "elder": "makehuman_system_assets/skins/old_african_male/old_darkskinned_male_diffuse.png",
}

BODY = dict(orcs=macro(.45, .92, .62), goblins=macro(.60, .66, .26), clans=macro(.4, .74, .5), men=macro(.35, .66, .5),
            elves=macro(.05, .58, .38), dwarves=macro(.5, .88, .72))

TRAIT = {
    "orcs": {"eyebrows/eyebrows-trans-forward": .9, "eyebrows/eyebrows-angle-down": .35, "eyebrows/eyebrows-trans-down": .4,
             "forehead/forehead-trans-backward": .55, "forehead/forehead-nubian-decr": .5,
             "nose/nose-scale-horiz-incr": .75, "nose/nose-flaring-incr": .8, "nose/nose-width1-incr": .8, "nose/nose-width2-incr": .6, "nose/nose-base-up": .35,
             "nose/nose-compression-compress": .45, "nose/nose-scale-vert-decr": .25,
             "chin/chin-width-incr": .8, "chin/chin-prognathism-incr": .75, "chin/chin-bones-incr": .7, "chin/chin-height-incr": .3,
             "mouth/mouth-scale-horiz-incr": .75, "mouth/mouth-lowerlip-volume-incr": .3, "mouth/mouth-angles-down": .45, "mouth/mouth-trans-forward": .35,
             "head/head-square": .55, "head/head-scale-horiz-incr": .25, "neck/neck-scale-horiz-incr": .7, "neck/neck-scale-depth-incr": .5,
             **both("cheek/*-cheek-bones-incr", .8), **both("cheek/*-cheek-inner-decr", .5), **both("eyes/*-eye-scale-decr", .35), **both("eyes/*-eye-push1-in", .3),
             **both("ears/*-ear-shape-pointed", .9), **both("ears/*-ear-scale-decr", .2), **both("ears/*-ear-rot-backward", .5)},
    "goblins": {"nose/nose-scale-vert-incr": .7, "nose/nose-scale-depth-incr": .95, "nose/nose-hump-incr": .7, "nose/nose-point-down": .7, "nose/nose-curve-convex": .6,
                "nose/nose-flaring-incr": .5, "nose/nose-width1-decr": .3,
                "chin/chin-triangle": .3, "chin/chin-prominent-incr": .35, "chin/chin-width-decr": .15, "chin/chin-bones-incr": .55, "neck/neck-double-incr": .25, "chin/chin-height-decr": .2,
                "mouth/mouth-scale-horiz-incr": .85, "mouth/mouth-upperlip-volume-decr": .7, "mouth/mouth-lowerlip-volume-decr": .6, "mouth/mouth-laugh-lines-in": .8,
                "head/head-triangular": -0.0, "head/head-invertedtriangular": .6, "head/head-fat-decr": .8, "head/head-age-incr": .95,
                "forehead/forehead-temple-decr": .6, "eyebrows/eyebrows-trans-forward": .95, "eyebrows/eyebrows-trans-down": .35,
                **both("eyes/*-eye-push1-in", .7), **both("cheek/*-cheek-bones-incr", 1), **both("cheek/*-cheek-inner-decr", .8), **both("eyes/*-eye-scale-incr", .15), **both("eyes/*-eye-bag-incr", 1),
                **both("ears/*-ear-shape-pointed", 1), **both("ears/*-ear-scale-incr", .9), **both("ears/*-ear-scale-vert-incr", .6), **both("ears/*-ear-wing-incr", .8), **both("ears/*-ear-rot-backward", .8)},
    "clans": {"head/head-rectangular": .35, "chin/chin-width-incr": .25, "eyebrows/eyebrows-trans-forward": .2, "head/head-fat-decr": .3,
              **both("cheek/*-cheek-bones-incr", .5), **both("cheek/*-cheek-inner-decr", .35)},
    "men": {},
    "elves": {"head/head-oval": .5, "head/head-scale-vert-incr": .2, "head/head-fat-decr": .45, "chin/chin-width-decr": .25, "chin/chin-triangle": .25,
              "nose/nose-scale-horiz-decr": .4, "nose/nose-greek-incr": .3, "neck/neck-scale-horiz-decr": .25, "eyebrows/eyebrows-angle-up": .35,
              **both("cheek/*-cheek-bones-incr", .75), **both("cheek/*-cheek-inner-decr", .3), **both("eyes/*-eye-corner2-up", .45), **both("eyes/*-eye-scale-incr", .15),
              **both("ears/*-ear-shape-pointed", 1), **both("ears/*-ear-scale-vert-incr", .55), **both("ears/*-ear-rot-backward", .35)},
    "dwarves": {"head/head-square": .4, "head/head-scale-horiz-incr": .3, "nose/nose-scale-horiz-incr": .55, "nose/nose-scale-depth-incr": .5, "nose/nose-volume-incr": .6,
                "nose/nose-width2-incr": .5, "nose/nose-flaring-incr": .4, "eyebrows/eyebrows-trans-forward": .38, "eyebrows/eyebrows-trans-down": .25,
                "neck/neck-scale-horiz-incr": .5, "chin/chin-width-incr": .5, "head/head-age-incr": .25,
                **both("cheek/*-cheek-volume-incr", .5), **both("cheek/*-cheek-bones-incr", .4), **both("ears/*-ear-scale-incr", .3), **both("ears/*-ear-lobe-incr", .6)},
}

LOOSE = ["nose/nose-hump", "nose/nose-width1", "nose/nose-width2", "nose/nose-width3", "nose/nose-scale-vert", "nose/nose-scale-depth", "nose/nose-scale-horiz", "nose/nose-volume",
         "nose/nose-flaring", "nose/nose-point-width", "chin/chin-width", "chin/chin-height", "chin/chin-prominent", "chin/chin-prognathism", "chin/chin-cleft", "chin/chin-bones", "chin/chin-jaw-drop",
         "mouth/mouth-scale-horiz", "mouth/mouth-lowerlip-volume", "mouth/mouth-upperlip-volume", "mouth/mouth-lowerlip-height", "mouth/mouth-cupidsbow", "mouth/mouth-philtrum-volume",
         "forehead/forehead-nubian", "forehead/forehead-scale-vert", "forehead/forehead-temple", "head/head-fat", "head/head-scale-horiz", "head/head-scale-depth", "neck/neck-double"]
PAIRS = ["cheek/*-cheek-bones", "cheek/*-cheek-inner", "cheek/*-cheek-volume", "eyes/*-eye-scale", "eyes/*-eye-height2", "eyes/*-eye-bag", "eyes/*-eye-bag-height", "ears/*-ear-scale",
         "ears/*-ear-wing", "ears/*-ear-lobe", "ears/*-ear-flap", "eyes/*-eye-height1", "eyes/*-eye-height3"]
WAYS = [("nose/nose-point", "up", "down"), ("nose/nose-base", "up", "down"), ("nose/nose-trans", "up", "down"), ("mouth/mouth-trans", "up", "down"), ("mouth/mouth-angles", "up", "down"),
        ("eyebrows/eyebrows-trans", "up", "down"), ("eyebrows/eyebrows-angle", "up", "down"), ("eyebrows/eyebrows-trans", "forward", "backward")]
FORMS = ["head-oval", "head-round", "head-square", "head-rectangular", "head-diamond", "head-invertedtriangular"]


def face(people, k):
    r = np.random.default_rng(9000 + 100 * PEOPLES.index(people) + k)
    age = {"orcs": (.15, .75), "goblins": (.2, .8), "clans": (.1, .8), "men": (.05, .85), "elves": (0, .22), "dwarves": (.25, .9)}[people]
    a = age[0] + (age[1] - age[0]) * ((k * .6180339 + .35) % 1)
    kind = r.random()
    race = (.78, .11, .11) if people in ("elves",) else [(1, 0, 0), (.7, .3, 0), (.7, 0, .3), (.45, .45, .1), (.85, 0, .15)][k % 5]
    mix = dict(BODY[people])
    head = macro(a, .62 + .25 * r.random(), .32 + .22 * r.random(), race)
    amount = {"elves": .26, "orcs": .42, "goblins": .55}.get(people, .50)
    extra = {}
    def add(n, x):
        extra[n] = extra.get(n, 0) + x
    for n in LOOSE:
        x = np.clip(r.normal(0, amount), -1, 1)
        add(n + ("-incr" if x > 0 else "-decr"), abs(x) * .8)
    for n in PAIRS:
        x = np.clip(r.normal(0, amount), -1, 1)
        lean = r.normal(0, .22 if people == "goblins" else .14)
        for s, e in (("l", 1), ("r", -1)):
            y = x + lean * e
            add(n.replace("*", s) + ("-incr" if y > 0 else "-decr"), abs(y) * .75)
    for n, up, down in WAYS:
        x = np.clip(r.normal(0, amount), -1, 1)
        add(n + "-" + (up if x > 0 else down), abs(x) * .6)
    add("head/" + FORMS[r.integers(len(FORMS))], .32 * r.random() + .05)
    for n, x in TRAIT[people].items():
        add(n, x * (.8 + .4 * r.random()))
    if people not in ("elves",):
        add("nose/nose-trans-in" if r.random() < .5 else "nose/nose-trans-out", .35 * r.random())
    return mix, head, extra, a


def person(people, k):
    mix, head, extra, age = face(people, k)
    W = rig()[1]
    body = shape(mix)
    h = shape({**head, **extra})
    plain = shape(macro(.3, .6, .45))
    plain = plain - heads(plain)[5]; h = h - heads(h)[5]
    d = rig()[0]; eye = plain[d["joints"][d["bones"]["eye.L"]["head"]]].mean(0)
    up = np.clip((plain[:, 1] - eye[1] - .26) / .50, 0, 1); back = np.clip((eye[2] - 1.05 - plain[:, 2]) / .5, 0, 1) * np.clip((plain[:, 1] - eye[1] + .5) / .4, 0, 1)
    k = np.maximum(up, back); k = (k * k * (3 - 2 * k))[:, None]
    ear = np.zeros(len(h)); i, m = target("ears/l-ear-scale-incr"); ear[i] = 1; i, m = target("ears/r-ear-scale-incr"); ear[i] = 1
    k = k * (1 - ear[:, None])
    h = h * (1 - k) + plain * k
    H = heads(body)[5]; h = h + H
    w = np.clip(W[:, 5] + .35 * W[:, 4], 0, 1)[:, None]
    return body * (1 - w) + h * w, age
