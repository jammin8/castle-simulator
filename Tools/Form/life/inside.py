import json, math, os
import numpy as np
from scipy import ndimage
from kit import SHAPES, seeded, TAU

ROOMS = {
    "smithy": (("crate", "tools", "barrel", "tools", "basket", "wheel"), ("anvil", "block")),
    "stable": (("sheaf", "tools", "bucket", "sheaf", "bucket"), ("straw", "straw", "straw")),
    "long stable": (("sheaf", "bucket", "tools", "sheaf", "bucket"), ("straw", "straw", "straw")),
    "barracks": (("bed", "bed", "chest", "bed", "spears", "bed", "chest", "shields"), ("table", "bench", "bench")),
    "brewhouse": (("barrel", "cask", "tub", "sacks", "barrel"), ("tub", "stool")),
    "joiner": (("boards", "board", "table", "tools"), ("sawhorse", "chips")),
    "cooper": (("barrel", "tub", "boards", "barrel"), ("block", "chips")),
    "armoury": (("spears", "shields", "crate", "arrows", "spears", "chest"), ("table",)),
    "timber barn": (("balks", "boards", "poles", "ladder", "balks", "board", "boards"), ("logs", "sawhorse", "chips")),
    "hay barn": (("balks", "boards", "poles", "ladder", "balks", "board", "boards"), ("logs", "sawhorse", "chips")),
    "latrine": (("bucket", "sack"), ()),
    "barracks privy": (("bucket",), ()),
    "wood store": (("firewood", "firewood", "woodheap", "tools"), ("block", "log")),
    "flour store": (("sacks", "sacks", "barrel", "sacks", "basket"), ("sack", "stool")),
    "pigsty": (("straw",), ("straw",)),
    "kennels": (("straw", "bucket"), ("straw",)),
    "cart shed": (("wheel", "barrow", "tools", "board"), ("cart",)),
    "mill": (("sack", "sacks", "barrel", "tools"), ("sacks", "basket")),
    "bakehouse": (("table", "sacks", "tub", "shelf", "firewood"), ("table",)),
    "kitchen": (("firewood", "sacks", "barrel", "tub", "sack", "crate", "bucket", "basket"), ("table", "block", "bucket", "stool")),
    "storehouse": (("sacks", "sacks", "barrel", "crate", "cask", "crate", "sacks"), ("sacks", "crate")),
    "pass lodging": (("bed", "chest", "bench", "bed"), ("table", "stool")),
    "harness": (("crate", "board", "bench", "chest"), ("table", "stool")),
    "farrier": (("crate", "tools", "barrel"), ()),
    "fletcher": (("arrows", "table", "basket", "board"), ("stool",)),
    "ostler's house": (("bed", "chest", "bench", "board"), ("table", "stool", "stool")),
    "old hall": (("pallet", "pallet", "bundle", "pallet", "chest", "pallet", "bundle", "bench"), ("bench", "stool", "bundle")),
    "saddler": (("table", "shelf", "tub", "chest"), ("stool",)),
    "weaver": (("loom", "basket", "bed", "chest"), ("stool", "basket")),
    "wash house": (("tub", "tub", "basket", "bench"), ("tub",)),
    "dyer": (("tub", "tub", "shelf", "basket", "jar"), ("tub",)),
    "chandler": (("shelf", "crate", "barrel", "bed"), ("table",)),
    "cordwainer": (("table", "shelf", "bed"), ("stool",)),
    "burnt": (("rubble", "board"), ("rubble",)),
    "guard lodge": (("spears", "bench", "bed", "shields"), ("table", "stool")),
    "arrow store": (("arrows", "crate", "arrows", "arrows", "crate", "shelf"), ("crate", "arrows")),
    "butcher": (("tub", "table", "barrel", "tub"), ("block",)),
    "cow house": (("sheaf", "bucket", "tools"), ("straw", "straw")),
    "oat store": (("sacks", "sacks", "basket", "sacks"), ("sack",)),
    "herdsman": (("pallet", "stool"), ()),
    "smokehouse": (("firewood",), ()),
    "larder": (("shelf", "barrel", "jar"), ()),
    "guest house": (("bed", "chest", "bed", "bench", "bed"), ("table", "bench", "bench")),
    "infirmary": (("pallet", "pallet", "pallet", "pallet", "shelf", "pallet"), ("table", "bucket", "stool")),
    "apple store": (("shelf", "basket", "crate", "basket", "barrel"), ("basket",)),
    "poultry": (("basket", "straw"), ("straw",)),
    "candle house": (("shelf", "tub", "crate", "jar"), ("table", "candles")),
    "alms house": (("pallet", "pallet", "bench", "pallet", "chest"), ("stool",)),
    "clerk": (("table", "shelf", "bed", "chest"), ("chair",)),
    "constable": (("table", "chest", "bench", "shelf", "spears", "bed"), ("table", "bench", "chair")),
    "cloth store": (("shelf", "crate", "chest", "crate"), ("table",)),
    "plumber": (("crate", "shelf", "firewood"), ("table",)),
    "cider": (("cask", "cask", "barrel", "tub"), ("tub",)),
    "masons": (("table", "tools", "board", "ashlar"), ("banker",)),
    "tile store": (("crate", "crate", "boards"), ("crate",)),
    "priest": (("bed", "chest", "shelf"), ("table", "stool")),
    "pass stables": (("sheaf", "bucket", "tools"), ("straw", "straw")),
    "postern guard": (("bench", "spears"), ("stool",)),
    "rope store": (("rope", "rope", "crate", "rope"), ()),
    "hay cote": (("hay", "hay", "sheaf"), ("hay",)),
    "salt house": (("barrel", "sack", "tub", "sack"), ()),
    "porter": (("bed", "bench", "chest"), ("table",)),
    "store under stair": (("barrel", "crate", "basket", "bucket"), ()),
    "cellar": (("cask", "cask", "barrel", "cask", "crate", "barrel", "cask", "barrel_down", "barrel"), ("crate", "barrel_down")),
    "old store": (("barrel", "barrel", "sacks", "crate"), ("barrel_down", "sack")),
    "great hall": (("pallet", "firewood", "pallet", "spears", "pallet", "chest", "candles", "pallet", "pallet"), ("table", "chair", "chair", "table", "bench", "bench", "table", "bench", "bench", "stool", "pallet", "tub", "bundle", "pallet", "bench_down", "bundle")),
    "chapel": (("candles", "bundle", "bundle", "bundle", "candles", "pallet"), ("lectern", "bundle", "stool")),
    "guard hall": (("spears", "pallet", "arrows", "pallet", "barrel", "pallet", "shields"), ("table", "stool", "stool", "bench")),
    "keep court": (("arrows", "arrows", "barrel", "barrel", "boards", "spears", "crate", "barrel", "ladder", "basket", "sacks", "barrow", "pallet", "pallet", "tub", "straw", "pallet", "bundle", "crate", "stones", "balks"), ()),
    "dormitory": (("pallet", "chest", "pallet", "pallet", "pallet", "chest", "pallet", "pallet", "bench"), ("stool", "pallet")),
    "stores": (("barrel", "sacks", "barrel", "sacks", "rope", "tub", "tub", "crate"), ("sack", "basket")),
    "buttery": (("cask", "barrel", "jar", "barrel", "basket"), ("bucket",)),
    "strongroom": (("chest", "chest"), ("straw", "bucket")),
    "lord's hall": (("chest", "boards", "candles", "bench", "candles"), ("table", "chair", "chair", "chair", "chair", "stool", "chair", "stool")),
    "great chamber": (("loom", "chest", "bed", "bed", "chest"), ("table", "chair", "chair", "stool", "basket")),
    "bedchamber": (("bed", "chest", "candles", "pallet", "shelf"), ("table", "chair", "brazier")),
    "fuel store": (("firewood", "woodheap", "firewood", "basket"), ("block",)),
    "tally house": (("table", "sacks", "crate", "chest"), ("stool", "basket")),
    "muleteers": (("sacks", "sheaf", "crate"), ("straw",)),
    "dovecote": (("ladder", "basket"), ("straw",)),
    "west terrace privy": (("bucket",), ()),
    "east terrace privy": (("bucket",), ()),
    "hall gallery": (("arrows", "stool"), ("stool",)),
    "fletcher's shop": (("arrows", "basket"), ("stool", "brazier")),
    "porter's lodge": ((), ("stool",)),
    "porter's lodge room": (("bed", "bench", "chest"), ("table",)),
    "screens passage": (("spears", "barrel", "barrel", "basket"), ()),
    "armoury west": (("arrows", "crate", "arrows", "spears", "arrows"), ("table", "basket")),
    "armoury east": (("shields", "jar", "spears"), ("grindstone", "anvil")),
    "lord's hall west": (("bench", "candles"), ("table", "chair", "chair", "chair", "chair", "stool")),
    "lord's hall east": (("chest",), ("chair", "stool", "stool")),
    "great chamber west": (("loom", "chest"), ("table", "chair", "chair", "basket")),
    "great chamber east": (("bed", "bed", "chest"), ("stool", "basket")),
    "bedchamber west": (("table", "pallet"), ("chair",)),
    "bedchamber east": (("bed", "chest"), ("table", "stool")),
    "gate chamber": (("stones", "stones", "sack", "sack"), ("brazier",)),
    "guard hall latrine": (("bucket",), ("basket",)),
    "dormitory latrine": (("bucket",), ("basket",)),
    "lords hall latrine": (("jar",), ("basket",)),
    "great chamber latrine": (("jar",), ("basket",)),
    "bedchamber latrine": (("jar",), ("basket",)),
    "watchroom": (("firewood", "pallet", "arrows", "pallet", "arrows", "barrel"), ("table", "stool", "jar")),
}
GATE = {
    "guard": (("spears", "bench", "shields", "barrel"), ("stool",)), "guard room": (("bench", "spears", "pallet", "arrows", "shields"), ("table", "stool")), "store": (("crate", "arrows", "barrel", "rope"), ("sack",)),
    "watch": (("arrows", "bench", "stones"), ("stool",)), "loft": (("poles", "crate", "rope", "arrows"), ("basket",)), "arms": (("spears", "arrows", "crate", "shields"), ("arrows",)),
    "winding room": (("bench", "rope", "stones"), ()), "murder room": (("stones", "stones", "barrel", "bucket"), ()), "lodge": (("bench", "pallet", "barrel"), ("stool",)), "casemate": (("arrows", "bench", "stones"), ("stool",)), "niche": (("bench",), ()), "recess": (("spears", "bench"), ()), "hut": (("bench", "barrel"), ("stool",)), "cap house": (("arrows", "stones"), ("stool",)), "gable room": (("arrows", "poles", "crate"), ("stool",)),
}
BEDS = {
    "great hall": 16, "dormitory": 18, "watchroom": 10, "lord's hall west": 7, "lord's hall east": 7, "chapel": 12, "guard hall": 10, "great chamber west": 5, "great chamber east": 4, "bedchamber west": 4, "bedchamber east": 2, "hall gallery": 4, "gate chamber": 2,
    "old hall": 12, "barracks": 10, "guest house": 7, "constable": 5, "infirmary": 8, "cloth store": 5, "hay barn": 4, "timber barn": 4, "pass lodging": 5, "ostler's house": 3, "harness": 2, "saddler": 3, "weaver": 3, "dyer": 3, "chandler": 3, "cordwainer": 3, "candle house": 3, "clerk": 3,
    "plumber": 2, "priest": 2, "cider": 2, "masons": 3, "herdsman": 1, "muleteers": 3, "tally house": 2, "alms house": 5, "joiner": 2, "cooper": 2, "apple store": 2, "screens passage": 2, "smithy": 1, "fletcher's shop": 1, "guard lodge": 2, "porter's lodge room": 1,
}
STORE = {
    "flour store": (("sacks", 8),), "oat store": (("sacks", 7), ("sack", 2)), "storehouse": (("sacks", 6), ("barrel", 4), ("bale", 2), ("crate", 2)), "stores": (("sacks", 9), ("barrel", 7), ("tub", 2)), "old store": (("sacks", 3), ("barrel", 4)), "cellar": (("cask", 16), ("barrel", 6)), "buttery": (("cask", 3), ("barrel", 4), ("shelf", 1)),
    "brewhouse": (("cask", 3), ("barrel", 3), ("tub", 2)), "salt house": (("barrel", 6), ("sacks", 1)), "larder": (("barrel", 2), ("shelf", 1)), "smokehouse": (("barrel", 2),), "cider": (("cask", 3), ("barrel", 4)), "tally house": (("sacks", 3), ("crate", 2)), "apple store": (("barrel", 2), ("shelf", 2)),
    "hay cote": (("hay", 4), ("sheaf", 5)), "long stable": (("sheaf", 5), ("saddles", 1)), "stable": (("sheaf", 4), ("saddles", 1)), "pass stables": (("sheaf", 4), ("saddles", 1)), "harness": (("saddles", 2),), "muleteers": (("saddles", 1), ("sacks", 1)), "cow house": (("sheaf", 4),),
    "arrow store": (("arrows", 9), ("crate", 3)), "armoury west": (("arrows", 6), ("spears", 2), ("crate", 2)), "armoury east": (("shields", 3), ("spears", 1)), "armoury": (("spears", 2), ("shields", 3), ("arrows", 3)), "fuel store": (("firewood", 3), ("sacks", 1)), "kitchen": (("barrel", 3), ("firewood", 2), ("sacks", 1)), "bakehouse": (("sacks", 2), ("firewood", 1), ("shelf", 1)),
    "keep court": (("arrows", 6), ("barrel", 7), ("firewood", 3), ("sheaf", 3), ("crate", 2)),
    "cloth store": (("bale", 5), ("shelf", 1)), "great chamber west": (("chest", 1),), "strongroom": (("chest", 3),),
}
MIDDLE = {
    "keep court": (("barrow", "tub", "bucket", "bucket", "henhut", "bench", "ladder", "trough"), ()),
    "smithy": (("tools", "tools", "barrel", "wheel"), ("anvil", "block", "grindstone")), "kitchen": (("tub", "bucket", "bucket", "basket", "shelf"), ("cauldron", "table", "cauldron", "block", "pot")), "bakehouse": (("tub", "bucket"), ("table", "table", "stool")), "brewhouse": (("bucket", "tub"), ("cauldron", "stool")), "stable": (("tools", "bucket", "bucket"), ("straw", "straw", "straw")), "long stable": (("tools", "bucket", "bucket"), ("straw", "straw", "straw")), "pass stables": (("tools", "bucket"), ("straw", "straw")),
    "flour store": (("basket", "tools"), ()), "oat store": (("basket",), ()), "storehouse": (("barrow", "tools"), ("table",)), "arrow store": (("shelf",), ()), "fletcher's shop": (("arrows", "arrows"), ("table", "stool")), "old hall": (("chest", "bundle", "firewood"), ("cauldron", "bench", "bundle", "bench")), "barracks": (("spears", "chest", "shields", "chest"), ("table", "bench", "bench")),
    "infirmary": (("shelf", "bier", "tub"), ("table", "bucket", "bench")), "guest house": (("bed", "chest", "bed"), ("table", "bench", "bench")), "stores": (("rope",), ("sack",)), "old store": ((), ("sack",)), "cellar": ((), ()), "buttery": (("jar", "basket"), ()), "salt house": (("tub",), ()), "larder": (("jar", "basket"), ()), "smokehouse": (("firewood",), ()), "hay cote": (("tools",), ()), "cider": (("tub",), ()),
    "chapel": (("candles", "bundle", "candles", "chest"), ("lectern", "bundle")), "guard hall": (("spears", "barrel", "shields", "arrows"), ("table", "table", "stool", "stool", "bench", "bench")), "dormitory": (("chest", "chest", "bench"), ("stool",)), "great hall": (("firewood", "candles", "chest", "tub"), ()), "armoury west": ((), ("table",)), "armoury east": (("jar",), ("grindstone", "anvil")), "armoury": (("chest",), ("table",)), "timber barn": (("balks", "ladder", "poles", "boards", "board"), ("logs", "sawhorse", "chips")), "hay barn": (("balks", "ladder", "poles", "boards", "board"), ("logs", "sawhorse", "chips")),
    "harness": (("bench", "chest"), ("table",)), "muleteers": (("rope",), ("straw",)), "cow house": (("tools", "bucket", "stool"), ("straw", "straw")), "cloth store": (("chest",), ("table",)), "fuel store": (("basket", "woodheap"), ()), "tally house": (("chest",), ("table",)),
}
WHY = {
    "keep court": "water, wood and arrows along the walls, barrels ready to block the door; the reserve waits round small fires in the middle",
    "smithy": "horseshoes and bolt heads through the night", "kitchen": "pottage for seven hundred, a thousand litres a meal", "bakehouse": "bread day and night", "brewhouse": "two litres of small beer a head", "flour store": "bread for the first two weeks", "oat store": "oats for sixty horses", "storehouse": "what the steward could buy before the road closed", "stores": "grain and salt meat for the long wait", "cellar": "beer and wine in two rows, the lane between them kept for the barrow",
    "old hall": "families from the lower valley sleep head to wall", "barracks": "one half sleeps while the other stands on the wall", "great hall": "the household eats in turns; whoever has no bed sleeps along the walls", "chapel": "the old and the children, who are safest behind the thickest walls", "guard hall": "the last guard sleeps in its boots", "dormitory": "the household on both sides, two to a pallet", "infirmary": "beds made ready for the hurt, still empty", "arrow store": "counted sheaves, nearest the door goes first", "armoury": "arms given out against a mark on the tally",
    "long stable": "horses stand two to a stall", "stable": "horses stand two to a stall", "pass stables": "mules for the pass", "hay cote": "the only hay, far from the walls and the fire arrows", "cloth store": "bales pushed together so that people can lie between them", "harness": "sixty saddles off sixty horses", "guest house": "three families where one lord slept", "watchroom": "the next watch sleeps under the platform", "great chamber west": "the lady's women and their children", "great chamber east": "the lady's women and their children", "lord's hall west": "clerks and captains, beds rolled out at dusk", "lord's hall east": "clerks and captains, beds rolled out at dusk",
}
FLOORS = (
    ("a store at the foot of the tower", ((("barrel", 3), ("sacks", 1)), ("crate", "rope", "ladder"), ()), ((("barrel", 2), ("crate", 2)), ("sacks", "tools", "bucket"), ())),
    ("the watch sleeps between two rounds", ((("pallet", 3),), ("chest", "bench"), ("stool",)), ((("pallet", 2),), ("bench", "shields", "chest"), ("jar",)), ((("pallet", 4),), ("chest",), ())),
    ("arrows and stones within reach of the loops", ((("arrows", 3), ("stones", 1)), ("bucket", "bench"), ()), ((("arrows", 2), ("stones", 2)), ("pavise", "crate"), ("stool",)), ((("stones", 2), ("arrows", 2)), ("spears", "bucket"), ())),
)
TOWER = (("arrows", "rope", "ladder", "arrows", "crate"), ("arrows", "barrel", "crate", "stones", "spears"), ("pallet", "chest", "bench", "shields"), ("arrows", "stones", "bucket", "crate"), ("bed", "bench", "barrel", "spears"), ("arrows", "arrows", "basket", "pavise"))


SEATS = ("bench", "stool", "chair")


def plans(y):
    here = os.path.dirname(os.path.abspath(__file__))
    files = [q for q in (os.path.join(here, "keep.json"), "Build/Form/keep/rooms.json") if os.path.exists(q)]
    if not files:
        return {}
    out = {}
    for r in json.load(open(max(files, key=os.path.getmtime))):
        at = next((q for q in y.places if q["part"] == "keep" and q["what"] == "room" and q["name"].replace("_", " ").replace("'", "") == r["name"].replace("'", "")), None)
        poly = np.array(r["outline"], float)
        if at is not None and abs(at["at"][1] - r["floor"]) < 0.5 and within(poly, *at["at"][[0, 2]]):
            out[at["name"]] = dict(poly=poly, floor=r["floor"], doors=[(q["to"], np.array(q["at"], float), q["width"]) for q in r["doors"]], hearth=r["hearth"])
    return out


def within(poly, x, z, gap=0.0):
    a, b = poly, np.roll(poly, -1, 0)
    hit = ((a[:, 1] > z) != (b[:, 1] > z)) & (x < (b[:, 0] - a[:, 0]) * (z - a[:, 1]) / np.where(np.abs(b[:, 1] - a[:, 1]) < 1e-9, 1e-9, b[:, 1] - a[:, 1]) + a[:, 0])
    if not gap or hit.sum() % 2 == 0:
        return bool(hit.sum() % 2)
    d = b - a
    t = np.clip(((np.array([x, z]) - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-9), 0, 1)
    return bool(np.hypot(*(a + d * t[:, None] - (x, z)).T).min() > gap)


def lane(y, points, wide, floor, why):
    for a, b in zip(points, points[1:]):
        a, b = np.asarray(a, float), np.asarray(b, float)
        long = np.hypot(*(b - a))
        if long > 0.05:
            d = (b - a) / long
            n = np.array([-d[1], d[0]]) * wide / 2
            y.clear([a - d * 0.2 + n, a - d * 0.2 - n, b + d * 0.2 + n, b + d * 0.2 - n], floor - 0.4, floor + 1.95, why)


HATCH = (("buttery", -14.25, -69.38, 1.0), ("stores", -14.25, -69.38, 1.0), ("dormitory", -13.22, -65.74, 0.8), ("stores", -13.22, -65.74, 1.1), ("lord's hall east", 15.44, -73.76, 0.8), ("armoury east", 15.44, -73.76, 1.1))


def keepclear(y, rooms):
    for name, x, z, wide in HATCH:
        for key, r in rooms.items():
            if key.replace("_", " ").replace("'", "") == name.replace("'", "") and within(r["poly"], x, z):
                e = wide / 2 + (0.6 if name in ("buttery", "dormitory", "lord's hall east") else 0.25)
                y.clear([(x - e, z - e), (x + e, z - e), (x + e, z + e), (x - e, z + e)], r["floor"] - 0.3, r["floor"] + 2.0, "hatch")
    for q in y.places:
        if "squint" in q["name"] and q["part"] == "keep":
            f = q["face"] / max(1e-6, np.hypot(*q["face"]))
            for e in (1, -1):
                lane(y, [q["at"][[0, 2]], q["at"][[0, 2]] + f * e * 1.1], 0.7, q["at"][1] - 1.3, "squint")
    for name, r in rooms.items():
        door = {to: at[[0, 2]] for to, at, _ in r["doors"]}
        c = r["poly"].mean(0)
        for to, at, wide in r["doors"]:
            if to in ("hatch", "trapdoor"):
                continue
            a, b = r["poly"], np.roll(r["poly"], -1, 0)
            d = b - a
            t = np.clip(((at[[0, 2]] - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-9), 0, 1)
            k = int(np.argmin(np.hypot(*(a + d * t[:, None] - at[[0, 2]]).T)))
            n = np.array([-d[k][1], d[k][0]]) / np.hypot(*d[k])
            n = n if n @ (c - at[[0, 2]]) > 0 else -n
            deep = 2.3 if "tower" in to and name.replace("_", " ") in ("stores", "kitchen") else 1.2 if "armoury" in name and "armoury" in to else max(0.8, wide * 0.75)
            lane(y, [at[[0, 2]] - n * 0.8, at[[0, 2]] + n * deep], wide + 0.2, r["floor"], f"door from {name} to {to}")
        plain = name.replace("_", " ")
        if plain == "keep court" and "Keep door" in door:
            for to in ("great hall", "great stair", "guard hall"):
                if to in door:
                    lane(y, [door["Keep door"], (door["Keep door"] + door[to]) / 2 * (1, 1), door[to]], 2.0, r["floor"], "last stand")
            lane(y, [door["great hall"], door["great stair"]], 1.6, r["floor"], "last stand") if "great hall" in door and "great stair" in door else None
        if plain == "great hall":
            z = r["poly"][:, 1].max()
            y.clear([(-0.3, z - 1.9), (2.2, z - 1.9), (2.2, z + 0.3), (-0.3, z + 0.3)], r["floor"] - 0.3, r["floor"] + 3.0, "shooting stand")
        if plain == "great hall" and r["hearth"]:
            fire = np.array(r["hearth"])[[0, 2]]
            goal = next((v for k, v in door.items() if "dais" in k), None)
            for to, at in door.items():
                if goal is not None and "screens" in to:
                    side = np.array([0, 1.75 if at[1] > fire[1] else -1.75])
                    lane(y, [at, fire + side, goal], 1.5, r["floor"], "through the great hall")
        if plain == "old store" and "trapdoor" in door:
            p = door["trapdoor"]
            y.clear([p + (a, b) for a in (-1, 1) for b in (-1, 1)], r["floor"] - 0.3, r["floor"] + 1.9, "trapdoor")
            if "cellar" in door:
                lane(y, [p, door["cellar"]], 0.9, r["floor"], "to the trapdoor")


def seat(y, t, names, r, level):
    u, v = (t.M[:, k][[0, 2]] / np.linalg.norm(t.M[:, k]) for k in (0, 2))
    c = t.poly.mean(0)
    long, deep = t.form.hi[0] - t.form.lo[0], t.form.hi[2] - t.form.lo[2]
    done, used = 0, {1: [], -1: []}
    side = 1 if r.random() < 0.5 else -1
    for name in names:
        for e in (side, -side):
            if used[e] and (name == "bench" or "bench" in used[e] or len(used[e]) > 1):
                continue
            form = y.form(name, y.choose(name, *c, r))
            off = deep / 2 + (form.hi[2] - form.lo[2]) / 2 + r.uniform(0.02, 0.2)
            along = r.uniform(-0.12, 0.12) if name == "bench" else long * (0.24 if used[e] else -0.24) + r.uniform(-0.1, 0.1)
            at = c + v * e * off + u * along
            got = y.put(name, *at, math.atan2(-v[0] * e, -v[1] * e), v=form.variant, y=level, r=r, wander=0.12, tries=5, loose=0.09 if name == "bench" else 0.35, lane=None, road=None)
            if got is not None:
                used[e].append(name)
                done += 1
                break
        side = -side
    small = [(n, k) for n in ("ware", "ware", "ware", "jar", "pot", "candles", "jar_down") if n in SHAPES for k in SHAPES[n]["use"] if max((y.form(n, k).hi - y.form(n, k).lo)[[0, 2]]) < deep * 0.86]
    for _ in range(int(r.choice([0, 1, 1, 2, 2, 3])) if small else 0):
        name, k = small[int(r.integers(0, len(small)))]
        at = c + u * long * r.uniform(-0.38, 0.38) + v * deep * r.uniform(-0.08, 0.08)
        done += y.put(name, *at, v=k, y=t.y1, over=True, r=r, wander=0.1, tries=5, lane=None, road=None) is not None
    return done


def sides(y, x, z, f, plan):
    out = []
    if plan is not None:
        c = plan["poly"].mean(0)
        for a, b in zip(plan["poly"], np.roll(plan["poly"], -1, 0)):
            d = b - a
            n = np.array([-d[1], d[0]]) / max(1e-9, np.hypot(*d))
            out.append((a, b, n if n @ (c - a) > 0 else -n))
    else:
        run = []
        for k in range(97):
            a = TAU * k / 96
            w = y.wall(x, f + 0.55, z, math.cos(a), math.sin(a), 12.0)
            p = None if w is None or np.hypot(*w[2][[0, 2]]) < 0.5 else (w[1][[0, 2]], w[2][[0, 2]] / np.hypot(*w[2][[0, 2]]))
            if p is not None and run and p[1] @ run[0][1] > 0.95 and abs((p[0] - run[0][0]) @ run[0][1]) < 0.15:
                run.append(p)
                continue
            if len(run) > 2:
                out.append((run[0][0], run[-1][0], np.mean([q[1] for q in run], 0)))
            run = [p] if p is not None else []
        if len(run) > 2:
            out.append((run[0][0], run[-1][0], np.mean([q[1] for q in run], 0)))
    return [q for q in out if np.hypot(*(q[1] - q[0])) > 0.9]


def along(y, walls_, name, count, f, r, gap=(0.03, 0.16), **how):
    done = []
    for a, b, n in sorted(walls_, key=lambda q: -np.hypot(*(q[1] - q[0])) * r.uniform(0.55, 1.0)):
        if len(done) >= count:
            break
        if r.random() < 0.5:
            a, b = b, a
        got = y.row(a, b, [(name, how)] * (count - len(done)), normal=n, y=f, r=r, gap=gap, lane=None, road=None, start=r.uniform(0.02, 0.25))
        done += got
    return done


def feast(y, x, z, turn, count, r, level, wares=True, road=None, lane=None):
    u = np.array([math.cos(turn), -math.sin(turn)])
    at, done = -0.5 * count * 2.05, 0
    for k in range(count):
        v = k % 2 if count > 1 else int(r.integers(0, 2))
        form = y.form("table", v)
        wide = form.hi[0] - form.lo[0]
        c = np.array([x, z]) + u * (at + wide / 2)
        got = y.put("table", *c, turn, y=level, v=v, r=r, wander=0.12, tries=8, loose=0.025, road=road, lane=lane)
        at += wide * 1.02 + r.uniform(0.03, 0.1)
        if got is not None:
            done += 1 + seat(y, got, ["bench", "bench"], r, level)
    return done


def beds(y, walls_, count, f, r):
    got = along(y, walls_, "pallet", count, f, r, (0.04, 0.34), turn=math.pi / 2)
    if len(got) < count:
        got += along(y, walls_, "pallet", count - len(got), f, r, (0.08, 0.5))
    n = len(got)
    for q in got:
        if r.random() < 0.55:
            c = q.poly.mean(0)
            a, b = max(zip(q.poly, np.roll(q.poly, -1, 0)), key=lambda e: np.hypot(*(e[1] - e[0])))
            d = (b - a) / np.hypot(*(b - a))
            e = d * np.hypot(*(b - a)) * 0.34 * (1 if r.random() < 0.5 else -1)
            n += y.put(str(r.choice(["bundle", "bundle", "bundle", "sack", "basket"])), *(c + e), y=q.y1, over=True, r=r, wander=0.16, tries=6, lane=None, road=None) is not None
    return n


def furnish(y, q, walls_, middle, r, plan=None, rows=(), sleepers=0, meal=0):
    x, h, z = q["at"]
    f = y.floor(x, z, h, up=1.0, down=1.6)
    if f is None:
        return 0
    n = 40
    hits = []
    for k in range(n):
        a = TAU * k / n
        d = np.array([math.cos(a), math.sin(a)])
        w = y.wall(x, f + 0.55, z, *d, 12.0)
        if w is not None and w[0] > 0.7:
            hits.append((w[1][[0, 2]], w[2][[0, 2]], w[0]))
    if len(hits) < 8:
        return 0
    reach = np.array([w[2] for w in hits])
    big = float(np.median(reach))
    for p in y.places:
        if p["what"] in ("door", "stair", "ladder", "hearth") and abs(p["at"][1] - f) < 1.2:
            c = p["at"][[0, 2]]
            if np.hypot(*(c - (x, z))) < reach.max() + 0.8:
                d = np.array([x, z]) - c
                long = np.hypot(*d)
                if long > 0.6:
                    u = np.array([-d[1], d[0]]) / long * 0.38
                    e = c + d * max(0.0, 1 - 0.4 / long)
                    y.clear([c + u, c - u, e + u, e - u], f - 0.2, f + 1.9, "way in " + q["name"])
    done = 0
    if rows or sleepers or meal:
        line = sides(y, x, z, f, plan)
        if meal and line:
            a, b, _ = max(line, key=lambda e: np.hypot(*(e[1] - e[0])))
            t = math.atan2(-(b - a)[1], (b - a)[0])
            n = np.array([math.sin(t), math.cos(t)])
            c = plan["poly"].mean(0) if plan is not None else np.array([x, z])
            for e in ((-1, 1) if meal > 3 else (0,)):
                done += feast(y, *(c + n * e * 2.0), t, meal // 2 if meal > 3 else meal, r, f)
        for name, count in rows:
            how = dict(turn=math.pi / 2) if name == "pallet" else {}
            got = beds(y, line, count, f, r) if name == "pallet" else along(y, line, name, count, f, r, (0.02, 0.1) if name != "arrows" else (0.02, 0.2), **how)
            done += got if name == "pallet" else len(got)
            if name in ("barrel", "crate", "sack", "bale"):
                for p in got[: int(count * 0.45)]:
                    if p.y1 - f < 1.15:
                        done += len(y.pile(p, [name], r, 0.06))
        if sleepers:
            done += beds(y, line, sleepers, f, r)
    order = r.permutation(len(hits))
    start = 0
    for name in walls_:
        for k in range(start, start + 9):
            at, m, long = hits[order[k % len(order)]]
            if np.hypot(*m) < 0.5:
                continue
            m = m / np.hypot(*m)
            p = at + m * (0.9 if long > 1.4 else long * 0.6)
            u = np.array([-m[1], m[0]]) * r.uniform(-0.5, 0.5)
            lean = SHAPES[name].get("stand") == "lean"
            side = math.pi / 2 if name in ("bed", "pallet") and r.random() < 0.3 else 0.0
            got = y.lean(name, *(p + u), -m[0], -m[1], y=f, r=r, tries=2, lane=None, road=None) if lean else y.snug(name, *(p + u), -m[0], -m[1], y=f, r=r, tries=2, turn=side, lane=None, road=None, gap=0.05)
            if got is not None:
                done += 1
                start = k + 1
                break
    left = list(middle)
    while left:
        name = left.pop(0)
        a = r.uniform(0, TAU)
        s = big * r.uniform(0.1, 0.6)
        px, pz = x + math.cos(a) * s, z + math.sin(a) * s
        if plan is not None:
            lo, hi = plan["poly"].min(0), plan["poly"].max(0)
            for _ in range(12):
                px, pz = r.uniform(lo, hi)
                if within(plan["poly"], px, pz, 0.45):
                    break
        got = y.put(name, px, pz, r.choice([0, math.pi / 2]) + math.atan2(*hits[0][1]) if name in ("table", "bench", "bed", "cart") else None, y=f, r=r, wander=big * 0.6 if plan is None else 0.8, tries=9, lane=None, road=None)
        if got is None:
            continue
        if plan is not None and not within(plan["poly"], *got.poly.mean(0)):
            y.drop(got)
            continue
        done += 1
        if name == "table":
            near = []
            while left and left[0] in SEATS and len(near) < 4:
                near.append(left.pop(0))
            done += seat(y, got, near or ["stool"], r, f)
    return done


def inpoly(poly, X, Z):
    hit = np.zeros(X.shape, bool)
    for a, b in zip(poly, np.roll(poly, -1, 0)):
        if a[1] != b[1]:
            hit ^= ((a[1] > Z) != (b[1] > Z)) & (X < (b[0] - a[0]) * (Z - a[1]) / (b[1] - a[1]) + a[0])
    return hit


def waiting(y, court):
    r = seeded("the reserve in the keep court")
    poly, floor, spots, made = court["poly"], court["floor"], [], 0
    lo, hi = poly.min(0), poly.max(0)
    doors = np.array([at[[0, 2]] for _, at, _ in court["doors"]])
    nx, nz = int((hi[0] - lo[0]) / 0.1) + 1, int((hi[1] - lo[1]) / 0.1) + 1
    X, Z = np.meshgrid(lo[0] + np.arange(nx) * 0.1, lo[1] + np.arange(nz) * 0.1)
    shut = ~inpoly(poly, X, Z)
    edge = ndimage.distance_transform_edt(~shut) * 0.1
    for g in y.guards:
        if g[1] < floor + 1 and g[2] > floor + 0.2 and np.all(g[0].min(0) < hi) and np.all(g[0].max(0) > lo):
            shut |= inpoly(g[0], X, Z)
    gap = ndimage.distance_transform_edt(~shut) * 0.1
    share = ndimage.uniform_filter((~shut).astype(float), 37)
    room = {}
    for j in range(0, nz, 3):
        for i in range(0, nx, 3):
            x, z = X[j, i], Z[j, i]
            if edge[j, i] > 2.2 and gap[j, i] > 1.15 and share[j, i] > 0.5 and np.hypot(*(doors - (x, z)).T).min() > 2.6:
                room[x, z] = share[j, i] + r.uniform(0, 0.18)
    who = ("spearmen of the second watch", "bowmen, their strings kept dry", "the smith's men and carters, given spears", "men from the lower valley under one sergeant", "the lord's own horsemen, on foot tonight", "spearmen who come off the west wall")
    for x, z in sorted(room, key=lambda q: -room[q]):
        if len(spots) == 6:
            break
        if any(math.hypot(x - a, z - b) < 3.4 for a, b in spots):
            continue
        with y.group("the reserve waits at a fire", "ready to go where the wall is weakest", who=who[len(spots)], inside="keep court", men=15):
            fire = y.put("firepit", x, z, r.uniform(0, TAU), y=floor, r=r, wander=0.35, tries=12, lane=0.0, road=None)
            if fire is None:
                continue
            c, a0 = fire.poly.mean(0), r.uniform(0, TAU)
            spots.append((float(c[0]), float(c[1])))
            made += 1
            for name, a, d in (("bench", 0.0, 1.35), ("spears", 1.5, 2.1), ("bench", 2.5, 1.45), ("bundle", 3.3, 1.75), ("bundle", 3.8, 1.9), ("stool", 4.4, 1.2), ("bundle", 5.1, 1.9), ("bucket", 5.7, 1.5)):
                if name in ("bench", "stool", "bucket") and r.random() < 0.2:
                    continue
                t, d = a0 + a + r.uniform(-0.22, 0.22), d * r.uniform(0.95, 1.12)
                made += y.put(name, c[0] + math.cos(t) * d, c[1] + math.sin(t) * d, math.atan2(math.cos(t), math.sin(t)) + r.uniform(-0.2, 0.2), y=floor, r=r, wander=0.35, tries=12, lane=0.0, road=None) is not None
    for x, z in spots:
        y.clear([(x + math.cos(a) * 2.3, z + math.sin(a) * 2.3) for a in np.arange(0, TAU, TAU / 12)], floor - 0.4, floor + 2.0, "men at a fire")
    y.say("fires at", ", ".join(f"({x:.1f}, {z:.1f})" for x, z in spots))
    y.say(f"keep court: {len(spots)} fires for the reserve, {made} things, about {min(80, len(spots) * 15)} men")
    return made


def offways(y, x, z, h, gap):
    for w in y.ways:
        a, b = w["line"][:-1, :3], w["line"][1:, :3]
        d = b - a
        t = np.clip(((x - a[:, 0]) * d[:, 0] + (z - a[:, 2]) * d[:, 2]) / np.maximum(d[:, 0] ** 2 + d[:, 2] ** 2, 1e-9), 0, 1)
        q = a + d * t[:, None]
        if np.any((np.hypot(q[:, 0] - x, q[:, 2] - z) < gap) & (abs(q[:, 1] - h) < 1.8)):
            return False
    return True


def all(y):
    count = rooms = 0
    lost = []
    plan = plans(y)
    keepclear(y, plan)
    for name, p in plan.items():
        if name.replace("_", " ") == "keep court" and y.mine(*p["poly"].mean(0), p["floor"]):
            count += waiting(y, p)
    r = seeded("great stair")
    for name, p in plan.items():
        if name.replace("_", " ") != "great stair" or not y.mine(*p["poly"].mean(0), p["floor"]):
            continue
        high = [d for _, d, _ in p["doors"] if d[1] > p["floor"] + 3]
        if high:
            head = np.mean([d for d in high], 0)
            with y.group("chest at the head of the great stair", "to be pushed down on whoever comes up", who="the guard of the hall"):
                spots = [(a, b) for a in np.arange(-2.6, 0.3, 0.2) for b in np.arange(-1.6, 1.7, 0.2) if min(np.hypot(head[0] + a - d[0], head[2] + b - d[2]) for d in high) > 0.95 and (y.floor(head[0] + a, head[2] + b, head[1]) or -99) > head[1] - 0.06]
                spots = [(a, b) for a, b in spots if offways(y, head[0] + a, head[2] + b, head[1], 0.75)]
                for a, b in sorted(spots, key=lambda q: -abs(q[1])):
                    got = y.put("chest", head[0] + a, head[2] + b, r.choice([0, math.pi / 2]), y=head[1], r=r, wander=0.05, tries=4, lane=None, road=None, guard=False)
                    if got is not None:
                        count += 1
                        break
                else:
                    y.say(len(spots), "spots tried at", np.round(head, 1))
                    y.why("chest")
                    y.say("no room for the chest on the great stair")
    for q in y.places:
        if q["what"] != "room" or q["part"] in ("farm", "places"):
            continue
        if not y.mine(*q["at"][[0, 2, 1]]) or q["name"] in getattr(y, "tops", ()):
            continue
        name = q["name"].replace("_", " ").lower()
        r = seeded("room", q["name"])
        if name.endswith(("lobby", "stair", "platform", "shelter")) or name == "latrine":
            continue
        why, rows, sleepers, meal = "a room in use", (), 0, 0
        gate = next((GATE[k] for k in sorted(GATE, key=len, reverse=True) if name.endswith(k)), None) if q["part"] == "gates" else None
        if gate:
            sets = gate
            sleepers = 2 if name.endswith(("guard", "guard room", "loft", "lodge")) else 0
        elif q["part"] == "towers" and "floor" in name:
            k = int(name[-1])
            tall = max(int(p["name"][-1]) for p in y.places if p["part"] == "towers" and p["what"] == "room" and p["name"][:-1] == q["name"][:-1])
            why, *kinds = FLOORS[0 if k == 0 else 1 if k < tall or tall == 1 else 2]
            rows, *sets = kinds[int(r.integers(0, len(kinds)))]
        else:
            key = max((k for k in ROOMS if name.startswith(k)), key=len, default=None)
            if key is None:
                lost.append(name)
                continue
            sets = ROOMS[key]
            long = lambda table: max((k for k in table if name.startswith(k)), key=len, default=None)
            sets, rows, sleepers, why = MIDDLE.get(long(MIDDLE), sets), STORE.get(long(STORE), ()), BEDS.get(long(BEDS), 0), WHY.get(long(WHY), "a craft goes on by day, and people sleep between the benches by night" if long(BEDS) else "kept for the siege")
            meal = 6 if name == "great hall" else 0
        rows = [(n, c) for n, c in rows if n in SHAPES]
        sets = [[n for n in part if n in SHAPES] for part in sets]
        with y.group(f"in the {name}", why, who=name, inside=q["name"]):
            got = furnish(y, q, *sets, r, plan.get(q["name"]), rows, sleepers, meal)
            if name.startswith("watchroom"):
                top = next((p for p in reversed(y.puts) if p is not None and p.form.name in ("table", "stool", "barrel") and abs(p.y0 - q["at"][1]) < 0.4), None)
                if top is not None:
                    got += y.put("horn", *top.poly.mean(0), y=top.y1, over=True, r=r, wander=0.25, tries=12, lane=None, road=None) is not None
        count += got
        rooms += got > 0
    with y.group("hearth tools", "beside every fire", who="cooks, household"):
        r = seeded("hearths")
        for q in y.places:
            if q["what"] != "hearth" or q["part"] not in ("wards", "keep", "gates", "towers") or np.hypot(*q["face"]) < 0.5 or not y.mine(*q["at"][[0, 2, 1]]):
                continue
            f = q["face"] / np.hypot(*q["face"])
            u = np.array([-f[1], f[0]]) * (1 if r.random() < 0.5 else -1)
            for e in (u, -u):
                p = q["at"][[0, 2]] + e * (q["size"][0] / 2 + 0.42) + f * 0.75
                if offways(y, p[0], p[1], q["at"][1], 0.6) and y.lean("hearthtools", *p, *-f, y=q["at"][1], r=r, tries=3, lane=None, road=None, foot=0.25) is not None:
                    count += 1
                    if r.random() < 0.6:
                        count += y.put("woodheap" if q["size"][0] > 1.4 else "basket", *(q["at"][[0, 2]] - e * (q["size"][0] / 2 + 0.6) + f * 0.5), y=q["at"][1], r=r, wander=0.4, tries=6, lane=None, road=None) is not None
                    break
    y.say(f"indoors: {count} in {rooms} rooms; no plan for:", ", ".join(lost) or "none")
