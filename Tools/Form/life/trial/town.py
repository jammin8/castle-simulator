import math
import numpy as np
import kit
import units
from kit import seeded, TAU, SHAPES
from inside import seat
from yard import BOX


FRONT = {
    "smithy wide": (("anvil", "tools", "barrel", "tools", "wheel"), ("grindstone", "basket", "board", "sack"), "smiths at work before the forge"),
    "stable stalls": (("sheaf", "tools", "bench", "dung"), ("trough", "bucket", "straw"), "grooms feed and muck out"),
    "barracks men's": (("bench", "tub", "washing"), ("shields", "bucket", "bench"), "the garrison washes and mends outside"),
    "barracks yard": (("bench", "spears", "shields", "bucket"), ("table", "bench", "barrel", "shields"), "the garrison eats and mends outside"),
    "brewhouse cart": (("cask", "barrel", "barrel", "tub"), ("sacks", "firewood", "bucket"), "casks out, malt and wood in"),
    "cooper": (("barrel", "barrel", "tub", "block"), ("boards", "barrel", "cask"), "staves in, barrels out"),
    "armoury": (("spears", "crate"), ("shields", "crate", "arrows"), "arms handed out"),
    "timber barn": (("balks", "ladder"), ("poles", "sledge", "board"), "beams and stakes for the next hole in the wall"),
    "hay barn": (("balks", "ladder"), ("poles", "sledge", "board"), "beams and stakes for the next hole in the wall"),
    "bakehouse": (("firewood", "basket", "bench"), ("sacks", "table", "tub"), "bread set to cool, wood for the oven"),
    "kitchen yard": (("firewood", "tub", "basket"), ("table", "barrel", "bucket", "block"), "cooks clean and chop outside"),
    "kitchen back": (("bucket", "basket"), ("woodheap", "tub"), "scullions wash up"),
    "storehouse undercroft": (("sacks", "barrow", "crate"), ("barrel", "cask", "crate"), "stores counted in"),
    "granary": (("sacks", "sack"), ("basket", "barrow"), "grain carried down"),
    "pass lodging": (("bench", "firewood"), ("barrel", "bucket"), "travellers wait"),
    "ostler's house": (("bench", "bucket", "tools"), ("firewood", "basket"), "the ostler's household"),
    "long stable": (("sheaf", "tools", "dung"), ("trough", "barrow"), "sixty horses eat here"),
    "harness house": (("bench", "rail"), ("crate", "wheel", "barrel"), "harness hung out and mended"),
    "farrier": (("anvil", "bucket"), ("rail", "basket"), "horses shod under the roof"),
    "fletcher": (("arrows", "bench"), ("board", "basket", "arrows"), "shafts and sheaves"),
    "old hall": (("bench", "firewood", "bundle"), ("tub", "bucket", "bench"), "valley families sleep here"),
    "saddler": (("bench", "dryrack"), ("tub", "barrel"), "hides soaked and stretched"),
    "weaver": (("basket", "bench"), ("tub", "basket"), "wool washed and spun"),
    "wash house": (("tub", "tub", "bucket"), ("firewood", "basket", "bucket"), "washing day"),
    "dyer": (("tub", "cauldron"), ("firewood", "tub", "basket"), "cloth steeped"),
    "chandler": (("crate", "jar"), ("barrel", "basket", "bench"), "tallow and candles"),
    "cordwainer": (("bench", "basket"), ("tub", "stool"), "shoes mended in the light"),
    "burnt house": (("door", "rubble", "board"), ("balks", "tools"), "burnt timber cleared, new timber waiting"),
    "guard lodge": (("spears", "bench"), ("brazier", "bucket"), "the gate watch"),
    "arrow store": (("arrows", "crate"), ("arrows", "barrow"), "arrows carried to the walls"),
    "butcher": (("block", "tub"), ("dryrack", "barrel", "bucket"), "beasts killed and salted"),
    "cow house": (("bucket", "sheaf", "stool"), ("tools", "straw", "barrow"), "milking and mucking"),
    "oat store": (("sacks", "basket"), ("sack", "barrow"), "oats for sixty horses"),
    "herdsman's cot": (("bench", "bucket"), ("firewood", "hurdle"), "the herdsman's household"),
    "smokehouse": (("firewood", "woodheap"), ("dryrack", "basket"), "meat smoked for the siege"),
    "larder": (("crate", "jar"), ("barrel", "basket"), "food kept cool"),
    "guest house": (("bench", "barrel"), ("chest", "bundle", "bench"), "noble guests turned out of beds"),
    "infirmary": (("bench", "bucket"), ("tub", "basket", "bier"), "the hurt carried in"),
    "apple store": (("basket", "crate"), ("barrel", "basket", "ladder"), "last fruit"),
    "poultry house": (("basket", "bucket"), ("sack", "trough"), "hens fed"),
    "candle house": (("jar", "crate"), ("firewood", "tub"), "wax and tallow"),
    "alms house": (("bench", "bundle"), ("bucket", "bench"), "the old and the sick"),
    "clerk's house": (("bench", "barrel"), ("firewood", "bucket"), "the clerk's household"),
    "constable's house": (("bench", "banner"), ("spears", "bench"), "orders given here"),
    "cloth store": (("crate", "basket"), ("crate", "chest"), "cloth and canvas"),
    "plumber's shop": (("crate", "bucket"), ("firewood", "ladder"), "lead for roofs, now for shot"),
    "cider house": (("barrel", "cask"), ("basket", "tub", "crate"), "casks filled"),
    "masons' lodge": (("banker", "tools"), ("ashlar", "board", "bucket"), "stone cut for the walls"),
    "tile store": (("ashlar", "crate"), ("barrow", "ladder"), "tiles and slates"),
    "priest's house": (("bench", "firewood"), ("barrel", "bucket"), "the priest's household"),
    "pass stables": (("sheaf", "bucket", "tools"), ("trough", "barrow", "sheaf"), "mules for the pass"),
    "postern guard": (("spears", "bench"), ("bucket", "brazier"), "the postern watch"),
    "rope store": (("rope", "poles"), ("rope", "crate"), "rope and poles"),
    "hay cote": (("hay", "tools"), ("sheaf", "barrow"), "hay for the pass"),
    "salt house": (("sack", "barrel"), ("tub", "crate"), "salt for the winter meat"),
    "porter's lodge": (("bench", "brazier"), ("barrel", "bucket"), "the keep porter"),
    "pigsty": (("trough", "bucket"), ("basket",), "swill for the pigs"),
    "kennels": (("bucket", "straw"), ("trough", "bench"), "hounds"),
    "latrine": (("bucket", "tools"), ("sack",), "ash and straw for the pit"),
    "barracks privy": (("bucket",), ("tools",), "ash for the pit"),
    "wood store": (("woodheap", "block"), ("sledge", "firewood", "log"), "wood for seven hundred"),
    "flour store": (("sacks", "basket"), ("sack", "barrow", "crate"), "flour carried to the bakehouse"),
    "fuel store": (("woodheap", "basket"), ("sack", "bucket"), "charcoal and kindling"),
    "tally house": (("crate", "sacks"), ("barrel", "bench", "basket"), "every sack is counted here"),
    "cart shed": (("wheel", "tools"), ("wheel", "barrel"), "carts mended"),
    "mill": (("sack", "sacks", "barrow"), ("sack", "barrel", "basket"), "grain in, flour out"),
    "dovecote": (("ladder", "basket"), ("bucket",), "eggs and young birds"),
    "joiner": (("door", "sawhorse", "chips", "boards"), ("board", "door", "bench", "table"), "doors and shutters mended"),
    "muleteers' shed": (("sheaf", "bench"), ("sacks", "bucket", "rope"), "pack loads made up"),
    "west terrace privy": (("bucket",), ("tools",), "ash for the pit"),
    "east terrace privy": (("bucket",), ("sack",), "ash for the pit"),
}


def zone(y, x, z):
    h = float(y.ground[y.cell(x, z)])
    if h < 14.8:
        return "west" if x < -15 else "middle" if x < 15 else "east"
    if h < 19.7:
        return "terrace west" if x < 0 else "terrace east"
    return "north"


def beside(y, *words):
    q = y.by(*words, what="door", part="wards") or y.by(*words, what="room", part="wards") or y.by(*words)
    if q is None:
        return None
    f = q["face"] / max(1e-6, np.hypot(*q["face"]))
    return tuple(q["at"][[0, 2]] + f * (2.5 if q["what"] in ("door", "stair") else 0.0))


def here(y, at):
    if y.core is None:
        return True
    return bool((y.walk & (np.hypot(y.X - at[0], y.Z - at[1]) < 3.0)).any())


def mouth(y, name):
    w = next((w for w in y.ways if w["name"] == name + "_passage"), None)
    if w is None:
        return None
    a, b = w["line"][-1][[0, 2]], w["line"][-2][[0, 2]]
    return tuple(a + (a - b) / max(1e-6, np.hypot(*(a - b))) * 2.0)


OWNER = {
    "smithy": ("the smith", "iron"), "stable": ("the grooms", "beasts"), "long stable": ("the grooms", "beasts"), "pass stables": ("the muleteers", "beasts"), "barracks": ("the garrison", "arms"), "guard lodge": ("the gate watch", "arms"), "armoury": ("the armourer", "arms"), "arrow store": ("the archers", "arms"), "postern guard": ("the postern watch", "arms"),
    "brewhouse": ("the brewer", "load"), "storehouse": ("the steward's men", "load"), "granary": ("the steward's men", "load"), "flour store": ("the baker's boys", "load"), "oat store": ("the grooms", "load"), "cloth store": ("the steward's men", "load"), "salt house": ("the salters", "load"), "cider house": ("the brewer", "load"), "apple store": ("the cooks", "load"), "tally house": ("the clerk of stores", "load"), "tile store": ("the masons", "stone"),
    "bakehouse": ("the baker", "oven"), "kitchen": ("the cooks", "oven"), "smokehouse": ("the smoker", "oven"), "larder": ("the cooks", "oven"), "butcher": ("the butcher", "oven"), "wash house": ("the washers", "water"), "dyer": ("the dyer", "water"), "saddler": ("the saddler", "craft"), "harness": ("the harness maker", "craft"), "weaver": ("the weaver", "craft"), "fletcher": ("the fletcher", "craft"), "cordwainer": ("the shoemaker", "craft"),
    "chandler": ("the chandler", "craft"), "candle house": ("the chandler", "craft"), "cooper": ("the cooper", "wood"), "joiner": ("the joiner", "wood"), "masons": ("the masons", "stone"), "plumber": ("the roofer", "stone"), "burnt": ("the carpenters", "wood"), "wood store": ("the woodcutters", "wood"), "fuel store": ("the woodcutters", "wood"), "cart shed": ("the carters", "carts"), "mill": ("the miller", "food"), "muleteers": ("the muleteers", "beasts"),
    "timber barn": ("the carpenters", "wood"), "hay barn": ("the carpenters", "wood"), "hay cote": ("the muleteers", "beasts"), "cow house": ("the dairymaids", "beasts"), "herdsman": ("the herdsman", "beasts"), "poultry house": ("the hen wife", "beasts"), "pigsty": ("the swineherd", "beasts"), "kennels": ("the huntsman", "beasts"), "ostler": ("the ostler's family", "home"),
    "old hall": ("families from the lower valley", "home"), "guest house": ("guests turned out of their beds", "home"), "alms house": ("the old people", "home"), "infirmary": ("the hurt and those who nurse them", "water"), "pass lodging": ("travellers who came too late to leave", "home"), "clerk": ("the clerk's family", "home"), "constable": ("the constable's household", "home"), "priest": ("the priest's household", "home"), "porter": ("the porter", "home"), "rope store": ("the rope maker", "craft"),
}


def houses(y):
    if not hasattr(y, "homes"):
        y.homes = []
        for q in y.places:
            if q["part"] == "wards" and q["what"] in ("door", "well", "hearth", "room"):
                name = q["name"].replace("_", " ")
                if "loft" in name or "hoist" in name or "privy" in name:
                    continue
                key = max((k for k in OWNER if name.startswith(k)), key=len, default=None)
                f = q["face"] / max(1e-6, np.hypot(*q["face"]))
                y.homes.append((*(q["at"][[0, 2]] + f * (0.7 if q["what"] == "door" else 0.0)), q["what"], key, float(q["at"][1])))
    return y.homes


def owner(y, x, z, far=16.0):
    best = min(((np.hypot(x - a, z - b), key) for a, b, what, key, h in houses(y) if key and what in ("door", "room")), default=(99.0, None))
    return OWNER[best[1]] if best[0] < far and best[1] else ("whoever sleeps nearest", "home")


STORE = {"firewood": 3, "sacks": 2, "barrel": 3, "crate": 3, "arrows": 4, "sheaf": 3, "basket": 2, "tub": 2, "bench": 1, "spears": 1, "ashlar": 3, "boards": 2, "bucket": 2, "cask": 2, "shields": 2, "stones": 2}


def fronts(y):
    seen = set()
    for q in y.places:
        if q["what"] != "door" or q["part"] != "wards":
            continue
        name = q["name"].replace("_", " ")
        if not y.mine(q["at"][0] + q["face"][0] * 0.6, q["at"][2] + q["face"][1] * 0.6, q["at"][1]) or any(w in name for w in ("loft", "hoist", "shed door", "dog door", "pig door")):
            continue
        key = max((k for k in FRONT if name.startswith(k)), key=len, default=None)
        if key is None:
            y.say("no front for", name)
            continue
        left, right, why = FRONT[key]
        r = seeded("front", key, name)
        if name in seen or key in seen:
            left, right = left[1:2], right[1:2]
        elif r.random() < 0.5:
            left, right = right, left
        seen |= {name, key}
        f = q["face"] / np.hypot(*q["face"])
        u = np.array([f[1], -f[0]])
        at = q["at"][[0, 2]]
        half = q["size"][0] / 2 + 0.42
        many = max(left, key=lambda n: STORE.get(n, 0)) if left else None
        rows = [[n for w in left for n in [w] * (int(r.integers(2, STORE[w] + 1)) if w == many and STORE.get(w, 0) > 1 else 1)], list(right[: int(r.integers(1, 3))])]
        with y.group(f"front of the {key}", why, who=key):
            for e, items in ((1, rows[0]), (-1, rows[1])):
                got = y.row(at + u * e * half, at + u * e * (half + 6.5), items, normal=f, y=q["at"][1], r=r, gap=(0.03, 0.22), lane=0.14, road=0.14)
                p = y.spot(*at, math.atan2(f[0], f[1]), r=r)
                units.stack(p, [g for g in got if g.form.name in ("crate", "barrel", "sack")], 0.45)
                for g in got:
                    if g.form.name in ("firewood", "bench", "sacks", "barrel") and r.random() < 0.3:
                        units.before(p, [g], {"firewood": "block", "bench": "basket", "sacks": "sack", "barrel": "bucket"}[g.form.name], 1.0, 0.1)


WALL = {"belongings", "timber", "stones", "horses", "sleepers", "stock", "wood", "arms", "lean", "surgeon", "carpenters", "cartpark", "cooks", "masons"}
LEAST = {"cartpark": 1, "wood": 2, "camp": 5, "sleepers": 3, "tables": 3}
HEART = {"cartpark": ("cart", "wagon"), "camp": ("tent", "sling"), "sleepers": ("pallet",), "tables": ("table",), "horses": ("rail",), "masons": ("ashlars",), "carpenters": ("balks", "logs"), "washers": ("washing", "tub"), "barricade": ("cheval", "cart_broken"), "cooks": ("cauldron",), "hayyard": ("hay", "sheaf"), "lean": ("leanto", "awning")}
OPEN = {"horses", "cartpark", "carpenters", "masons", "cooks", "timber", "stones", "wood"}
SIZE = {
    "horses": ((13.4, 3.7), (10.2, 3.7), (7.0, 3.7), (3.7, 3.6)), "sleepers": ((7.6, 3.1), (4.0, 3.1), (3.5, 2.9)), "camp": ((8.2, 6.4), (7.4, 5.8), (5.6, 5.4), (3.6, 4.8)), "cartpark": ((8.4, 4.2), (6.3, 4.0), (4.2, 3.9), (2.1, 3.8)),
    "stock": ((5.4, 2.3), (4.2, 2.1), (3.2, 1.7), (2.3, 1.2)), "wood": ((7.4, 2.6), (5.6, 2.5), (3.9, 2.3), (3.8, 1.2), (2.2, 1.1)), "carpenters": ((8.6, 5.8), (7.4, 5.2), (6.4, 4.6), (5.4, 3.7), (4.7, 3.1)), "masons": ((7.4, 5.8), (6.4, 5.2), (5.4, 4.8), (5.0, 3.5)), "cooks": ((7.4, 5.4), (6.4, 4.8), (5.4, 4.4), (4.6, 3.5)), "belongings": ((3.6, 1.8), (2.6, 1.6)), "timber": ((6.6, 3.2), (4.9, 2.8), (4.4, 2.3)), "stones": ((4.4, 3.2), (3.4, 2.7)),
    "tables": ((8.8, 2.9), (6.8, 2.7), (4.7, 2.6), (2.8, 2.4)), "washers": ((6.6, 4.4), (5.8, 3.4), (5.4, 2.8)), "surgeon": ((5.0, 4.0), (4.2, 3.4)), "arms": ((4.6, 2.4), (3.6, 2.2), (2.8, 1.7), (2.2, 1.2)), "barricade": ((5.0, 3.4), (4.2, 3.0), (3.6, 2.6), (3.2, 1.9)),
    "cattle": ((6.6, 5.4), (5.4, 4.6), (4.6, 4.2)), "sheep": ((4.7, 4.4), (4.4, 2.6), (2.6, 2.6)), "geese": ((2.7, 2.6), (2.5, 2.5)), "hayyard": ((6.0, 5.2), (5.0, 4.8), (4.2, 4.0), (4.0, 2.6)), "food": ((6.2, 3.0), (3.2, 2.8)), "lean": ((4.8, 2.9), (3.6, 2.6), (3.4, 2.3)),
}
PLAN = {
    "low west": (
        ("horses", 15, "long stable", "harness house", "farrier"), ("lean", 14, "smithy", "farrier", dict(use="smith", who="the smith", why="a second anvil in the dry, for bolt heads")), ("cartpark", 15, "ostler's house", "harness house", "smithy", "brewhouse"), ("camp", 17, "saddler", "ward well", "brewhouse", "smithy"), ("horses", 15, "ostler's house 2", "ostler's house", "smithy"),
        ("stock", 12, "brewhouse", "barracks men's", dict(name="barrel", who="the brewer", why="small beer for a week, two layers, the bungs up")), ("wood", 13, "brewhouse", "smithy", "saddler"), ("sleepers", 15, "saddler", "dovecote", "barracks men's"), ("wood", 14, "smithy", "latrine", "ostler's house"),
        ("sleepers", 16, "latrine", "kennels", "ostler's house"), ("stock", 14, "harness house", "long stable", dict(name="sheaf", who="the grooms", why="oat sheaves for the next feed")),
    ),
    "low middle": (
        ("tables", 16, "barracks yard", "old hall", "arrow store"), ("food", 15, "old hall", "weaver", "dyer"), ("lean", 14, "cordwainer", "dyer 2", "weaver", dict(use="work", who="the shoemaker", why="boots mended in the dry, for men who stand on stone all night")), ("camp", 17, "old hall 2", "weaver", "old hall", "cordwainer"), ("sleepers", 14, "old hall", "old hall 2", "weaver"), ("washers", 14, "wash house", "weaver", "dyer 2"), ("wood", 13, "wash house", "dyer 2", "dyer"), ("sleepers", 15, "dyer", "cordwainer", "arrow store"),
        ("stock", 12, "arrow store", "armoury", dict(name="arrows", who="the archers", why="thirty thousand shafts, the sheaves nearest the stairs go first")), ("cartpark", 15, "dyer", "old hall", "armoury"), ("stock", 14, "dyer 2", "cordwainer", "wash house", dict(name="barrel", who="the washers", why="filled from the spring and kept full in case the roofs burn")),
        ("camp", 15, "dyer", "arrow store", "wash house"), ("sleepers", 14, "weaver", "wash house", "barracks yard"),
    ),
    "low east": (
        ("cattle", 15, "cow house", "herdsman's cot", "butcher"), ("carpenters", 16, "timber barn", "hay barn", "cooper", "burnt house"), ("horses", 15, "stable stalls", "butcher", "smokehouse"), ("lean", 15, "cow house", "oat store", "smokehouse", dict(use="beasts", who="the dairymaids", why="calves and a lame horse that find no stall")), ("camp", 17, "burnt house", "chandler", "oat store"), ("sheep", 14, "herdsman's cot", "oat store", "hay barn"),
        ("stock", 12, "cooper", "burnt house", dict(name="barrel", who="the cooper", why="new barrels, soaked and waiting to be filled")), ("sleepers", 15, "chandler", "burnt house", "butcher"), ("cartpark", 15, "oat store", "timber barn", "hay barn", "stable stalls"), ("wood", 13, "smokehouse", "burnt house", "cooper"), ("stock", 12, "oat store", "cow house", dict(name="sacks", who="the grooms", why="oats for the horses, counted by the day")),
        ("sleepers", 14, "burnt house", "herdsman's cot", "cooper"),
    ),
    "terrace west": (
        ("cooks", 15, "kitchen yard", "kitchen back", "bakehouse"), ("camp", 17, "guest house", "candle house", "guest house 2"), ("tables", 15, "kitchen yard", "bakehouse", "larder", "guest house"), ("lean", 15, "flour store", "bakehouse", "candle house", dict(use="stores", who="the baker", why="flour and peas that the stores cannot hold")), ("wood", 13, "bakehouse", "kitchen back", "kitchen yard"), ("sleepers", 14, "guest house 2", "guest house", "candle house"), ("surgeon", 14, "infirmary", "flour store"),
        ("stock", 12, "flour store", "bakehouse", dict(name="sacks", who="the baker", why="flour for tomorrow, carried across before light")), ("washers", 14, "terrace well", "infirmary", "poultry house"), ("sleepers", 14, "infirmary", "flour store", "poultry house"), ("geese", 13, "poultry house", "larder", "infirmary", dict(why="fat geese, the last to be eaten")), ("wood", 14, "candle house", "infirmary", "guest house"),
        ("stock", 13, "larder", "kitchen back", dict(name="barrel", who="the cooks", why="salt meat and peas in brine")), ("cartpark", 14, "flour store", "poultry house", "candle house"),
    ),
    "terrace east": (
        ("lean", 15, "storehouse undercroft", "cider house", "cloth store", dict(use="stores", who="the steward's men", why="stores that found no room under a roof")), ("cartpark", 16, "tally house", "storehouse undercroft", "clerk's house"), ("masons", 15, "masons' lodge", "plumber's shop", "constable's house 2", "cloth store"), ("stock", 13, "storehouse undercroft", "clerk's house", dict(name="sacks", who="the steward's men", why="wheat and peas that the storehouse cannot hold")), ("camp", 17, "clerk's house", "constable's house", "apple store"), ("sleepers", 14, "cloth store", "clerk's house"),
        ("stock", 13, "cider house", "apple store", dict(name="barrel", who="the steward's men", why="cider and vinegar")), ("stock", 13, "storehouse undercroft", "tally house", "constable's house", dict(name="crate", who="the clerk of stores", why="candles, nails and lead, three high so that they can be counted")), ("tables", 14, "constable's house", "clerk's house"), ("wood", 14, "constable's house 2", "clerk's house", "apple store"),
        ("sleepers", 14, "apple store", "constable's house 2", "plumber's shop"), ("sheep", 13, "cider house", "apple store", "cloth store"),
    ),
    "north": (
        ("camp", 18, "pass lodging", "priest's house", "salt house"), ("horses", 15, "pass stables", "muleteers' shed", "hay cote"), ("cartpark", 16, "muleteers' shed", "granary", "salt house"), ("hayyard", 13, "hay cote", "pass lodging"), ("lean", 15, "pass stables", "muleteers' shed", "granary", dict(use="beasts", who="the muleteers", why="mules that find no stall")), ("sheep", 15, "hay cote", "salt house", "granary"), ("sleepers", 15, "pass lodging", "priest's house", "postern guard"),
        ("masons", 16, "priest's house", "pass stables", "salt house"), ("wood", 14, "pass lodging", "priest's house", "postern guard"), ("stock", 13, "salt house", "granary", dict(name="barrel", who="the salters", why="brine tubs for the winter meat")), ("sleepers", 15, "muleteers' shed", "granary", "pass stables"), ("tables", 15, "postern guard", "pass stables", "muleteers' shed"),
        ("camp", 17, "priest's house", "salt house", "postern guard"), ("stock", 14, "pass stables", "muleteers' shed", dict(name="sheaf", who="the muleteers", why="fodder for forty mules")),
    ),
    "keep": (),
}
WHY = {"cattle": "the last cows, for milk and then for meat", "sheep": "driven in from the valley for meat", "geese": "fat geese, the last to be eaten"}


def anchor(y, name):
    second = name.endswith(" 2")
    name = name[:-2] if second else name
    if name == "ward well" or name == "terrace well":
        q = next((q for q in y.places if q["what"] == "well" and q["name"].replace("_", " ") == name), None)
        return None if q is None else tuple(q["at"][[0, 2]])
    found = [q for q in y.places if q["what"] == "door" and q["part"] == "wards" and q["name"].replace("_", " ").startswith(name)]
    if second:
        found = [q for q in found if q["name"].endswith("_2")]
    if not found:
        return None if second else beside(y, name)
    q = found[0]
    return tuple(q["at"][[0, 2]] + q["face"] / max(1e-6, np.hypot(*q["face"])) * 2.2)


def lay(y, what, spots, far, k, facts, sizes=None, pull=0.12):
    r = seeded("lay", what, k)
    ways = (True, None) if what in OPEN else (True,) if what in WALL else (None,)
    for (w, d), wall in ((q, e) for q in sizes or SIZE[what] for e in ways):
        for at in spots:
            p = y.find(w, d, *at, far, wall, r=r, need=0.95 if w < 3.3 else 0.91 if w < 5 else 0.87, pull=pull)
            if p is None:
                continue
            p.free = what in WALL and not wall
            had, busy = len(y.puts), y.busy.copy()
            if what in ("cattle", "sheep", "geese"):
                units.pen(y, p, what, facts.get("why", WHY[what]))
            elif what == "arms":
                units.arms(y, p, facts["kit"])
            else:
                getattr(units, what)(y, p, **facts)
            made = [q for q in y.puts[had:] if q is not None]
            if len(made) >= LEAST.get(what, 3) and (what not in HEART or any(q.form.base in HEART[what] for q in made)):
                return p
            for q in made:
                y.drop(q)
            y.busy = busy
    return None


def plan(y):
    made, miss, laid = [], [], []
    name = "all" if y.core is None else y.WARDS[y.core]
    todo = [(ward, k, e) for ward, entries in PLAN.items() if y.core is None or ward == name for k, e in enumerate(entries)]
    for wide in (1.0, 2.1):
        left = []
        for ward, k, (what, far, *spots) in todo:
            facts = spots.pop() if isinstance(spots[-1], dict) else {}
            at = [q for q in (anchor(y, s) for s in spots) if q is not None and BOX[0] < q[0] < BOX[1] and BOX[2] < q[1] < BOX[3]]
            had = len(y.puts)
            p = lay(y, what, at if wide == 1 else at[:1], far * wide, ward + str(k), facts) if at else None
            if p is None:
                left.append((ward, k, (what, far, *spots, facts) if facts else (what, far, *spots)))
                continue
            laid.append((what + facts.get("name", ""), p.x, p.z))
            made.append(f"{what} {facts.get('name', facts.get('use', ''))} {p.w:.1f}x{p.d:.1f}:{sum(q is not None for q in y.puts[had:])}")
        todo = left
    y.say("laid out:", "; ".join(made) or "nothing")
    y.say("no room for:", "; ".join(f"{e[0]} by {e[2]}" for _, _, e in todo) or "nothing")
    return laid


GOODS = {
    "barrel": "kept full in case the roofs burn", "sacks": "peas and barley, counted every evening", "crate": "nails, candles and lead, three high so that they can be counted", "arrows": "sheaves counted out to each man who goes up", "sheaf": "oat sheaves for the next feed",
}
FITS = {
    "oven": ("wood", "stock barrel", "tables", "stock sacks", "belongings"), "load": ("stock crate", "cartpark", "stock sacks", "stock barrel", "timber"), "beasts": ("horses", "stock sheaf", "cartpark", "sleepers", "belongings"), "arms": ("stock arrows", "tables", "timber", "stones", "sleepers"),
    "water": ("washers", "stock barrel", "wood", "sleepers"), "wood": ("timber", "wood", "cartpark"), "stone": ("stones", "timber", "cartpark"), "craft": ("wood", "belongings", "sleepers", "stock barrel"), "home": ("sleepers", "belongings", "wood", "camp", "tables"), "iron": ("wood", "cartpark", "stock barrel"), "carts": ("cartpark", "timber", "wood"),
}
SPARE = ("sleepers", "wood", "belongings", "timber", "stock barrel", "cartpark", "camp", "stones")


def fill(y, laid, most=18):
    from scipy import ndimage
    done, dead, turn, reach = [], np.zeros(y.walk.shape, bool), 0, 0.0
    while turn < most * 3 and len(done) < most:
        turn += 1
        far = np.where(dead, 0, ndimage.distance_transform_edt(y.open()) * y.STEP)
        j, i = np.unravel_index(np.argmax(far), far.shape)
        reach = float(far[j, i])
        if reach < 0.8:
            break
        x, z = float(y.X[j, i]), float(y.Z[j, i])
        who, use = owner(y, x, z)
        pick = []
        for n, key in enumerate(FITS[use] + SPARE):
            what, name = (key + " ").split(" ")[:2]
            sizes = [s for s in SIZE[what] if min(s) * 0.5 < reach + 0.3 and max(s) * 0.5 < reach * 2.2 + 0.6]
            near = min((math.hypot(x - a, z - b) for w, a, b in laid if w == what + name), default=40.0)
            if sizes and near > (6.5 if what in ("wood", "stock", "belongings") else 9.0):
                pick.append((n * 0.5 - max(sizes[0]) * 0.22 - min(near, 30) / 15 + 0.9 * sum(w == what + name for w, _, _ in laid), what, name, sizes))
        p = None
        for _, what, name, sizes in sorted(pick)[:4]:
            facts = dict(name=name, who=who, why=GOODS[name]) if name else dict(who=who) if what in ("wood", "timber", "stones") else {}
            had = len(y.puts)
            p = lay(y, what, [(x, z)], reach + 2.2, f"fill {turn}", facts, sizes, 0.3)
            if p is not None:
                laid.append((what + name, p.x, p.z))
                done.append(f"{what} {name}:{sum(q is not None for q in y.puts[had:])}")
                break
        dead |= np.hypot(y.X - (p.x if p else x), y.Z - (p.z if p else z)) < (0.6 if p else 0.9)
    y.say(f"filled {len(done)} open spots, widest left {reach:.1f} m:", ", ".join(done))


def posts(y):
    stairs = sorted((q for q in y.places if q["what"] == "stair" and q["name"].startswith("ward_to_wall")), key=lambda q: (q["at"][0] > 0, q["at"][2]))
    miss = []
    for k, q in enumerate(stairs):
        at = tuple(q["at"][[0, 2]] + q["face"] * 1.5)
        if here(y, at) and lay(y, "arms", [at], 14, k, dict(kit=k)) is None:
            miss.append(q["name"])
    for g in ("Crown_gate", "West_gate", "East_gate", "Pass_gate"):
        at = mouth(y, g)
        if at is not None and here(y, at) and lay(y, "barricade", [at], 17, g, dict(why="carts and timber ready to close the way behind the gate")) is None:
            miss.append("barricade " + g)
    y.say("no arms or barricade at:", "; ".join(miss) or "none missing")


def wells(y):
    count, r = 0, seeded("town", "wells")
    for q in y.places:
        near = q["what"] == "well" and q["part"] == "wards" and "hole" not in q["name"]
        if not near and q["name"] not in ("spring_trough_2", "cistern_trough"):
            continue
        c = q["at"][[0, 2]]
        if not here(y, c):
            continue
        name = q["name"].replace("_", " ")
        free = y.walk & ~y.taken & ~y.busy
        with y.group(f"water at the {name}", "people queue from before light; the buckets keep their places", who="the drawers of water"):
            best = None
            for a in np.arange(0, TAU, 0.2):
                for bend in (-0.12, 0.0, 0.12):
                    pts, t = [c + 2.35 * np.array([math.cos(a), math.sin(a)])], a
                    for _ in range(11):
                        t += bend
                        pts.append(pts[-1] + 0.44 * np.array([math.cos(t), math.sin(t)]))
                    pts = np.array(pts)
                    score = free[y.cell(pts[:, 0], pts[:, 1])].sum() + r.uniform(0, 0.9)
                    if best is None or score > best[0]:
                        best = score, pts
            had = len(y.puts)
            for a in best[1]:
                y.put("bucket" if r.random() < 0.86 else "jar", *(a + r.normal(0, 0.06, 2)), r=r, wander=0.15, tries=4, lane=0.4)
            queue = sum(p is not None for p in y.puts[had:])
            for what, n in (("tub", 2), ("barrel", 2), ("sledge", 1), ("bench", 1), ("trough", 1)):
                for _ in range(n):
                    for _ in range(16):
                        a = r.uniform(0, TAU)
                        got = y.put(what, *(c + r.uniform(2.3, 5.4) * np.array([math.cos(a), math.sin(a)])), a + (0 if what != "sledge" else math.pi / 2), r=r, wander=0.4, tries=5)
                        if got is not None:
                            if what == "sledge":
                                y.put("barrel", *got.poly.mean(0), y=got.y1, over=True, r=r, wander=0.15, tries=7, lane=None, road=None)
                            break
            count += sum(p is not None for p in y.puts[had:])
            y.say(f"{name}: {queue} in the queue, {sum(p is not None for p in y.puts[had:])} things")
    return count


def small(y):
    r = seeded("town", "small", y.core or 0)
    done = {}
    wells_ = [q["at"][[0, 2]] for q in y.places if (q["what"] == "well" or "spring_trough" in q["name"] or "trough" in q["name"]) and q["part"] == "wards"]

    def near(what, w, d, at, far, wall, why, who, then, dry=0.0):
        for scale in (1.0, 0.9):
            p = y.find(w * scale, d * scale, *at, far, wall, r=r, need=0.94)
            if p is None or min(np.hypot(*(q - (p.x, p.z))) for q in wells_) < dry:
                continue
            with y.group(what, why, who=who):
                got = p.snug(what, 0, 0, 0, -1, slide=0.5, lane=0.05) if wall else p.put(what, 0, 0, 0.0, wander=0.5)
                done[what] = done.get(what, 0) + (got is not None)
                if got is not None:
                    for name, a, b in then:
                        p.put(name, a + r.normal(0, 0.12), b + r.normal(0, 0.12), wander=0.5, tries=8)
                    return

    def each(*words):
        for w in words:
            at = anchor(y, w)
            if at is not None and BOX[0] < at[0] < BOX[1] and BOX[2] < at[1] < BOX[3] and here(y, at):
                yield at

    for k, at in enumerate(each("smithy", "saddler", "old hall 2", "burnt house", "oat store", "guest house 2", "candle house", "cider house", "constable's house 2", "priest's house", "salt house")):
        near("privy", 2.0, 1.9, at, 16, True, "seven hundred people need more than three privies", "anyone", (("bucket", 1.0, 0.3), ("tools", -0.95, -0.4))[: 1 + k % 2], 12.0)
    for at in each("poultry house", "ostler's house", "cordwainer", "pass lodging", "herdsman's cot"):
        near("henhut", 2.2, 2.4, at, 13, True, "hens brought in with the families", "hens", (("straw", 0.3, 1.0), ("basket", 1.0, 0.2), ("bucket", -1.0, 0.4)))
    for at in each("storehouse undercroft", "granary", "brewhouse"):
        near("hoist", 3.2, 3.0, at, 11, None, "sacks and casks lifted off the carts", "the carriers", (("sacks", -1.3, 0.9), ("barrel", 1.4, -0.9), ("barrow", -1.4, -0.9), ("sack", 0.5, 1.4)))
    for at in each("smokehouse", "saddler", "butcher", "larder"):
        near("dryrack", 2.8, 1.7, at, 12, None, "hides, fish and meat dried for the weeks to come", "cooks and tanners", (("tub", 1.3, 0.7), ("basket", -1.3, 0.6)))
    y.say("small buildings:", done)


RUNS = {
    "oven": ((("firewood", 2, 4), ("block", 0, 1), ("basket", 1, 2)), (("barrel", 2, 4), ("tub", 1, 2), ("bucket", 1, 2)), (("firewood", 1, 2), ("woodheap", 1, 1), ("bench", 1, 1))),
    "load": ((("barrel", 3, 6), ("bucket", 0, 1)), (("crate", 3, 5), ("basket", 1, 2)), (("sacks", 2, 3), ("barrow", 0, 1), ("tools", 0, 1)), (("barrel", 2, 3), ("sacks", 1, 2), ("bale", 1, 2))),
    "beasts": ((("sheaf", 3, 6), ("tools", 1, 2)), (("trough", 1, 1), ("bucket", 2, 3), ("saddles", 1, 1), ("tools", 1, 2)), (("saddles", 1, 2), ("barrow", 0, 1), ("sheaf", 1, 3))),
    "arms": ((("shields", 2, 3), ("spears", 1, 2)), (("pavise", 3, 5), ("bench", 1, 1)), (("arrows", 3, 6), ("crate", 1, 3)), (("bench", 1, 1), ("shields", 1, 2), ("bucket", 1, 2))),
    "wood": ((("balks", 1, 2), ("boards", 1, 2), ("ladder", 0, 1)), (("poles", 1, 1), ("board", 2, 4), ("barrel", 0, 1)), (("firewood", 2, 4), ("block", 1, 1))),
    "stone": ((("ashlars", 1, 2), ("ashlar", 2, 4), ("tools", 1, 2)), (("ladder", 1, 2), ("board", 1, 3), ("barrow", 1, 1), ("bucket", 1, 2))),
    "craft": ((("bench", 1, 1), ("tub", 1, 2), ("basket", 1, 3)), (("barrel", 1, 2), ("hides", 1, 1), ("tub", 1, 2)), (("firewood", 1, 2), ("barrel", 1, 1), ("basket", 1, 2))),
    "home": ((("bench", 1, 1), ("firewood", 1, 2), ("barrel", 1, 1), ("bucket", 1, 2)), (("bundle", 2, 4), ("chest", 1, 1), ("basket", 1, 2)), (("barrel", 1, 1), ("tub", 1, 2), ("bench", 1, 1), ("tools", 0, 1))),
    "water": ((("tub", 2, 3), ("bucket", 2, 4), ("bench", 1, 1)), (("barrel", 2, 4), ("bucket", 2, 3), ("ladder", 1, 1))),
    "iron": ((("wheel", 2, 3), ("barrel", 1, 2), ("basket", 1, 2)), (("firewood", 1, 2), ("basket", 2, 3), ("tools", 2, 3))),
    "carts": ((("wheel", 2, 4), ("board", 1, 2), ("tools", 1, 1)), (("barrow", 1, 2), ("wheel", 1, 2), ("barrel", 1, 1))),
}


def runs(y, most):
    r = seeded("town", "runs", y.core or 0)
    band = np.argwhere(y.open() & (y.room > 0.4) & (y.room < 0.9))
    if not len(band):
        return
    band = band[r.permutation(len(band))[:500]]
    from scipy import ndimage
    gz, gx = np.gradient(ndimage.gaussian_filter(y.room, 0.8))
    found = []
    for j, i in band:
        n = np.array([gx[j, i], gz[j, i]])
        if np.hypot(*n) < 1e-3:
            continue
        n /= np.hypot(*n)
        x, z, level = float(y.X[j, i]), float(y.Z[j, i]), float(y.H[j, i])
        hits = [y.wall(x, level + h, z, -n[0], -n[1], 2.0) for h in (0.3, 0.8)]
        if any(h is None or abs(h[2][1]) > 0.5 for h in hits) or abs(hits[0][0] - hits[1][0]) > 0.25:
            continue
        m = hits[0][2][[0, 2]] / np.hypot(*hits[0][2][[0, 2]])
        if m @ n < 0.6:
            continue
        at, gap, u = np.array([x, z]), hits[0][0], np.array([m[1], -m[0]])
        good = []
        for e in (-1, 1):
            t = 0.0
            while t < 4.2:
                c = at + u * e * (t + 0.35)
                h = y.level(*c)
                seen = [y.wall(c[0], h + q, c[1], -m[0], -m[1], 2.2) for q in (0.3, 0.8)]
                if abs(h - level) > 0.14 * t + 0.12 or any(q is None or abs(q[0] - gap) > 0.16 for q in seen):
                    break
                t += 0.35
            good.append(t)
        if sum(good) > 1.7:
            found.append((at, m, level, gap, good))
    count, used, lengths = 0, [], []
    while len(used) < most and found:
        free = y.open()
        best = None
        for q in found:
            at, m, level, gap, good = q
            if any(np.hypot(*(at - a)) < 3.4 for a in used):
                continue
            u = np.array([m[1], -m[0]])
            foot = at - m * (gap - 0.45)
            ends = []
            for e, end in zip((-1, 1), good):
                t = 0.0
                while t < end:
                    c = foot + u * e * (t + 0.25)
                    if not free[y.cell(*c)] or not free[y.cell(*(c + m * 0.45))]:
                        break
                    t += 0.25
                ends.append(t)
            long = sum(ends)
            if long < 1.9:
                continue
            who, use = owner(y, *at)
            door = min((np.hypot(at[0] - a, at[1] - b) for a, b, what, key, h in houses(y) if what != "room"), default=30.0)
            score = min(long, 7.0) - 0.16 * door + r.uniform(0, 0.6)
            if best is None or score > best[0]:
                best = score, foot - u * ends[0], foot + u * ends[1], m, level, who, use, long, at
        if best is None:
            break
        _, a, b, m, level, who, use, long, at = best
        used.append(at)
        kinds = RUNS.get(use, RUNS["home"])
        pick = kinds[int(r.integers(0, len(kinds)))]
        items = [n for n, lo, hi in pick for _ in range(int(r.integers(lo, hi + 1))) if n in SHAPES]
        if long > 5.5:
            other = kinds[int(r.integers(0, len(kinds)))]
            items += [n for n, lo, hi in other for _ in range(int(r.integers(lo, hi + 1))) if n in SHAPES and other is not pick]
        with y.group("kept against the wall", f"{who} keep this here, out of the way", who=who):
            got = y.row(a, b, items, normal=m, y=None, r=r, gap=(0.02, 0.14), out=0.35, start=r.uniform(0, 0.4), lane=0.14, road=0.14)
            p = y.spot(*((a + b) / 2), math.atan2(m[0], m[1]), r=r)
            up = units.stack(p, [g for g in got if g.form.name in ("barrel", "crate", "sack", "bale")], 0.5)
            two = units.before(p, [g for g in got if g.form.name in ("barrel", "crate", "arrows", "sacks")], got[0].form.name if got and got[0].form.name in ("barrel", "crate", "arrows") else "sack", 0.35)
            count += len(got) + len(up) + len(two)
        lengths.append(long)
        for e in (a, b):
            y.shut(*e, 0.7)
        found = [q for q in found if np.hypot(*(q[0] - at)) > 3.0]
    y.say(f"kept against walls: {count} things in {len(used)} runs, {', '.join(f'{q:.0f}' for q in sorted(lengths)[::-1])} m")


def hung(y):
    r = seeded("town", "hung", y.core or 0)
    count = 0
    with y.group("by the door", "a light over the door and a rope on its peg", who="the household"):
        for q in y.places:
            if q["what"] != "door" or q["part"] != "wards" or not here(y, q["at"][[0, 2]]) or any(w in q["name"] for w in ("loft", "hoist", "shed", "dog", "pig", "privy", "latrine")):
                continue
            f = q["face"] / np.hypot(*q["face"])
            u = np.array([f[1], -f[0]])
            at = q["at"][[0, 2]] + f * 0.7
            side = r.choice([-1, 1])
            if "bracket" in SHAPES and r.random() < 0.55:
                count += y.hang("bracket", *(at + u * side * (q["size"][0] / 2 + 0.4)), *-f, 1.95, y=q["at"][1], r=r) is not None
            if "ropehung" in SHAPES and r.random() < 0.3:
                count += y.hang("ropehung", *(at - u * side * (q["size"][0] / 2 + 0.7)), *-f, 1.45, y=q["at"][1], r=r) is not None
    y.say("hung on walls:", count)


SCENES = [
    ("table left at a meal", "{who} ate here when the horn blew", ("oven", "home", "arms", "iron", "load", "craft", "water", "beasts", "wood", "stone"), "table", ()),
    ("a load dropped", "{who} ran to the wall and left it", ("load", "carts", "oven", "stone", "beasts", "wood"), "barrow", ("sack", "crate_end", "basket_down")),
    ("bench work", "{who} works outside while there is light", ("craft", "wood", "iron", "arms", "home"), "bench", ("chips", "tools_down", "stool", "basket")),
    ("a cooking fire", "{who} cook for themselves", ("home", "arms", "beasts", "water"), "firepit", ("stool", "pot", "woodheap", "log", "stool")),
    ("a wheel off", "{who} took it off and were called away", ("carts", "iron", "load", "beasts"), "cart_broken", ("tools_down", "block", "wheel_flat")),
    ("dogs fed", "scraps for the watch dogs", ("arms", "oven", "beasts"), "tub", ("straw", "bucket_down")),
]


def scenes(y, most=2):
    r = seeded("town", "scenes", y.core or 0)
    made = []
    doors = [q for q in houses(y) if q[2] == "door" and q[3] and here(y, q[:2])]
    order = [0] + [1 + (k + 2 * (y.core or 0)) % (len(SCENES) - 1) for k in range(len(SCENES) - 1)]
    for name, why, uses, first, then in (SCENES[k] for k in order):
        done = 0
        if len(made) >= most:
            break
        for k in r.permutation(len(doors)):
            a, b, _, key, _ = doors[k]
            who, use = OWNER[key]
            if done or use not in uses:
                continue
            f = y.form(first, SHAPES[first]["use"][0])
            w, d = f.hi[0] - f.lo[0] + 0.7, f.hi[2] - f.lo[2] + 1.3
            p = y.find(w, d, a, b, 6.5, None, r=r, need=0.95, pull=0.3)
            if p is None:
                continue
            with y.group(name, why.format(who=who), who=who):
                got = p.put(first, 0, 0, 0.0, wander=0.3, tries=8)
                if got is None:
                    continue
                done += 1
                if first == "table":
                    seat(y, got, ["bench", "stool", "stool_down"][: int(r.integers(2, 4))], r, y.level(*got.poly.mean(0)))
                else:
                    units.ring(p, (0, 0), [n for n in then if n in SHAPES], (max(w, d) - 0.7) / 2 + 0.25, first == "firepit")
        if done:
            made.append(name)
    y.say("scenes:", ", ".join(made) or "none")


def trodden(y):
    r = seeded("town", "trodden", y.core or 0)
    want = {"beasts": ("straw", "straw", "straw"), "carts": ("straw", "chips"), "oven": ("chips",), "wood": ("chips", "chips", "straw"), "load": ("straw",), "stone": ("chips",)}
    done = 0
    k = dict(r=r, road=None, lane=None, guard=False, tries=3)
    with y.group("trodden into the ground", "dropped by the carts and beasts that pass", who="carters, grooms"):
        for a, b, what, key, h in houses(y):
            use = OWNER[key][1] if key else None
            if what != "door" or use not in want or not here(y, (a, b)):
                continue
            for _ in range(int(r.poisson(1.5))):
                t, out = r.uniform(0, TAU), 1.0 + r.gamma(1.5, 1.6)
                x, z = a + math.cos(t) * out, b + math.sin(t) * out
                if y.walk[y.cell(x, z)]:
                    done += y.put(str(r.choice(want[use])), x, z, wander=0.6, **k) is not None
        for q in [q for q in y.puts if q is not None and q.form.name in ("sawhorse", "block", "firewood", "hay", "sheaf", "cart", "rail") and y.y_near(q)]:
            if r.random() < 0.3:
                done += y.put("chips" if q.form.name in ("sawhorse", "block", "firewood") else "straw", *(q.poly.mean(0) + r.normal(0, 0.7, 2)), wander=0.6, **k) is not None
    y.say("trodden in:", done)


LOOSE = {
    "barrow": ("tools_down", "rope", "bucket_down"), "cart": ("sack", "rope", "wheel_flat"), "wagon": ("sheaf_down", "rope"), "washing": ("basket_down", "basket"), "tub": ("tub_up", "bucket_down"), "sawhorse": ("board_flat", "tools_down"), "ashlars": ("ashlar", "tools_down", "rope"),
    "banker": ("ashlar", "tools_down"), "sacks": ("basket", "sack"), "stall": ("crate", "basket_down"), "tent": ("bundle", "jar_down", "stool_down"), "leanto": ("board_flat", "ladder_flat"), "ladder": ("rope",), "crane": ("rope", "ashlar"), "hoist": ("rope", "sack"), "privy": ("bucket_down",), "trough": ("bucket_down",), "bench": ("jar", "stool"),
}


def litter(y, most=12):
    r = seeded("town", "litter", y.core or 0)
    anchors = [q for q in y.puts if q is not None and q.form.name in LOOSE and y.y_near(q)]
    done = 0
    with y.group("loose things", "left where they were last used", who="anyone"):
        for q in r.permutation(len(anchors)):
            if done >= most:
                break
            a = anchors[q]
            name = str(r.choice(LOOSE[a.form.name]))
            c, t = a.poly.mean(0), r.uniform(0, TAU)
            way = np.array([math.cos(t), math.sin(t)])
            f = y.form(name, y.choose(name, *c, r))
            reach = max((a.poly - c) @ way) + 0.5 * min(f.hi[0] - f.lo[0], f.hi[2] - f.lo[2]) + r.uniform(0.05, 0.3)
            done += y.put(name, *(c + way * reach), r=r, wander=0.4, tries=6) is not None
    y.say("loose things:", done)


def orphans(y):
    live = [q for q in y.puts if q is not None]
    at = np.array([q.poly.mean(0) for q in live])
    wide = np.array([np.ptp(q.poly, axis=0).max() for q in live])
    gone = {}
    for k, q in enumerate(live):
        if wide[k] > 1.0 or q.y1 - q.y0 > 1.1 or q.mode in ("hang", "post") or q.form.name in ("straw", "chips") or not y.y_near(q) or y.room[y.cell(*at[k])] < 0.95:
            continue
        far = np.hypot(*(at - at[k]).T) - wide / 2 - wide[k] / 2
        far[k] = 99
        same = np.abs(np.array([p.y0 for p in live]) - q.y0) < 1.0
        big = same & (far < 0.75) & (wide > 1.0)
        few = same & (far < 0.6)
        above = (np.hypot(*(at - at[k]).T) < 0.5) & (np.array([p.y0 for p in live]) > q.y0 + 0.2)
        if above.any() or big.any() or few.sum() >= 2:
            continue
        gone[q.form.name] = gone.get(q.form.name, 0) + 1
        y.drop(q)
    y.say("small things standing alone taken away:", gone or "none")


def firelane(y):
    from walls import trace
    for q in y.places:
        if q["what"] != "walk" or not q["name"].startswith("wall_") or int(q["name"][5:].split("/")[0]) > 5 or not (y.region[0] - 8 < q["at"][0] < y.region[1] + 8 and y.region[2] - 8 < q["at"][2] < y.region[3] + 8):
            continue
        d, line = trace(y, q)
        n = np.array([d[1], -d[0]])
        n = n if n @ (np.array([0.0, -50.0]) - q["at"][[0, 2]]) > 0 else -n
        for _, x, h, z in line:
            for deep in (0.7, 1.5):
                a, b = np.array([x, z]) + n * (q["size"][0] / 2 + deep)
                if y.walk[y.cell(a, b)]:
                    y.disc(a, b, 0.8)


def strips(y):
    q = y.gate("Crown_gate")
    if q is not None:
        f = -q["face"] / np.hypot(*q["face"])
        u = np.array([f[1], -f[0]])
        c = q["at"][[0, 2]]
        y.clear([c + f * d + u * e for d in (19.0, 28.0) for e in (-4.6, 4.6)], q["at"][1] - 2, q["at"][1] + 3, "unloading court")
    roads = [w for w in y.ways if w["name"] in ("Crown_gate_passage", "West_gate_passage", "East_gate_passage", "Pass_gate_passage", "West_ramp_passage", "East_ramp_passage", "Keep_door_passage")]
    q = y.by("barracks yard", what="door") or y.by("barracks", what="door")
    if q is not None:
        f = q["face"] / np.hypot(*q["face"])
        u = np.array([f[1], -f[0]])
        c = q["at"][[0, 2]]
        y.clear([c + f * d + u * e for d in (1.0, 7.5) for e in (-3.6, 3.6)], q["at"][1] - 1.5, q["at"][1] + 3, "muster place")
    for q in y.places:
        top = y.gate(q["name"]) if q["what"] == "ramp" else None
        if top is not None:
            a, b = q["at"][[0, 2]], top["at"][[0, 2]]
            d = (b - a) / max(1e-6, np.hypot(*(b - a)))
            y.strip(a - d * 1.2, b, q["size"][0] / 2)
    for name in ("West_ramp", "East_ramp"):
        at = mouth(y, name)
        if at is not None:
            y.strip(np.array(at) + (0, -1.5), np.array(at) + (0, -2.5), 3.4)
    for w in roads:
        for e in ((0, 1), (-1, -2)):
            a, b = w["line"][e[0]][[0, 2]], w["line"][e[1]][[0, 2]]
            d = (a - b) / max(1e-6, np.hypot(*(a - b)))
            y.strip(a, a + d * 3.5, 2.3)
    if BOX[0] < 22.4 < BOX[1] and BOX[2] < -66.2 < BOX[3]:
        h = y.level(22.4, -66.2)
        y.clear([(x, z) for x in (22.0, 22.8) for z in (-66.6, -65.9)], h - 1.0, h + 6.0, "the keep's water pipe")
    y.bare = []
    for x, z, w, d in BARE:
        if BOX[0] < x < BOX[1] and BOX[2] < z < BOX[3]:
            h = y.level(x, z)
            y.bare.append((x, z, w / 2, d / 2, h))
            y.clear([(x + a * w / 2, z + b * d / 2) for a in (-1, 1) for b in (-1, 1)], h - 1.6, h + 3.0, "muster ground")
    from walls import trace
    for q in y.places:
        if q["what"] == "walk" and q["name"].startswith("wall_6/"):
            d, line = trace(y, q)
            n = np.array([d[1], -d[0]])
            n = n if n[1] < 0 else -n
            for _, x, h, z in line:
                y.disc(*(np.array([x, z]) + n * (q["size"][0] / 2 + 0.95)), 0.8)
                y.shut(x, z, q["size"][0] / 2 + 0.15)
        elif q["what"] == "ramp" and q["at"][0] > 0:
            top = y.gate("East_ramp")
            if top is not None:
                a, b = q["at"][[0, 2]], top["at"][[0, 2]]
                side = np.array([q["size"][0] / 2 + 1.35, 0])
                y.strip(a + (b - a) * 0.35 + side, a + (b - a) * 0.85 + side, 1.25)


BARE = ((-1.0, -49.8, 20.0, 6.0), (-14.0, -90.4, 10.0, 5.0))


SECOND = ((-13.0, -16.0, 5.0, 3.0), (13.0, -15.0, 6.5, 3.1))


def secondline(y):
    for n, (x, z, wide, open_) in enumerate(SECOND):
        if not (y.region[0] < x < y.region[1] and y.region[2] < z < y.region[3]):
            continue
        r = seeded("town", "second line", n)
        level = y.level(x, z)
        sides = []
        for e in (-1, 1):
            hits = [y.wall(x, level + h, z + dz, e, 0.0, wide * 0.8) for dz in (-3.6, -1.8, 0.0, 1.8, 3.6) for h in (0.5, 1.2)]
            far = [abs(h[1][0] - x) for h in hits if h is not None]
            if len(far) < 4:
                continue
            edge = x + e * min(far)
            doors = sum(abs(a - edge) < 2.0 and abs(b - z) < 4.5 for a, b, what, key, h in houses(y) if what == "door")
            home = {int(y.ward(edge - e * d, z + dz, level)) for d in (0.3, 2.2) for dz in (-3.0, 3.0)}
            sides.append((len(home) > 1, doors, -min(far), e, edge, home))
        if not sides:
            y.say("second line", n + 1, ": no wall beside the street")
            continue
        _, _, _, e, edge, home = min(sides)
        other = x - e * min((abs(h[1][0] - x) for h in (y.wall(x, level + 0.6, z + dz, -e, 0.0, 6.0) for dz in (-3.0, 0.0, 3.0)) if h is not None), default=wide / 2)
        y.clear([(a, b) for a in (other, other + e * open_) for b in (z - 5.2, z + 5.2)], level - 1.2, level + 2.6, f"way beside second line {n + 1}")
        if y.core is not None and home != {y.core}:
            continue
        had = len(y.puts)
        with y.group("ready for a second line", "carts, casks and beams to close this street if the wall is lost", who="the garrison"):
            k = dict(y=level, r=r, lane=None, road=None)
            for name, at, turn in (("cart", -2.9, math.pi / 2), ("cart", 2.7, math.pi / 2), ("balks", 0.2, 0.0), ("poles", 1.1, 0.0), ("barrel", -0.9, 0.0), ("barrel", -1.4, 0.0), ("barrel", 4.3, 0.0), ("cheval", -4.4, 0.0), ("poles", -0.3, 0.0), ("log", 0.7, 0.0), ("barrel", 4.9, 0.0), ("stones", -4.9, 0.0)):
                y.snug(name, edge - e * 0.6, z + at, e, 0.0, turn=turn, slide=1.0, tries=14, **k)
        y.say(f"second line {n + 1}: {sum(q is not None for q in y.puts[had:])} things, street {abs(edge - other):.1f} m wide")
        y.why("cart", "balks", "poles", "barrel")


def lights(y):
    r = seeded("town", "lights")
    seen, count = [], 0
    with y.group("lights along the ways", "nobody can work or run in the dark", who="guards"):
        for name, wide, line in sorted(y.trails, key=lambda q: -len(q[2])):
            for k in range(int(5.5 / y.STEP), len(line) - 6, int(2.5 / y.STEP)):
                a = line[k]
                if any(np.hypot(*(a - q)) < 17 for q in seen):
                    continue
                near = np.argwhere((np.hypot(y.X - a[0], y.Z - a[1]) < 5.5) & y.walk & ~y.taken & ~y.busy & (y.room > 0.3) & (y.room < 0.8))
                for j, i in near[r.permutation(len(near))[:10]]:
                    if y.put("torch", y.X[j, i], y.Z[j, i], None, r=r, wander=0.15, tries=2) is not None:
                        seen.append(a)
                        count += 1
                        break
    with y.group("banners", "to call the companies together", who="guards"):
        for at in [mouth(y, g) for g in ("Crown_gate", "West_gate", "East_gate", "Pass_gate", "West_ramp", "East_ramp")] + [beside(y, w) for w in ("barracks", "constable's house", "armoury")]:
            if at is None or not (BOX[0] < at[0] < BOX[1] and BOX[2] < at[1] < BOX[3]) or not here(y, at):
                continue
            x, z = at
            count += y.put("banner", x, z, 1.2, r=r, wander=4.5, tries=24, loose=0.5) is not None
    y.say("lights and banners:", count)


def fires(y):
    from inside import inpoly
    from scipy import ndimage
    r = seeded("ward fires", y.core)
    free = y.walk & ~y.taken & ~y.busy & ~(y.open() ^ (y.walk & ~y.taken & ~y.busy))
    lo, hi = np.array([y.region[0], y.region[2]]), np.array([y.region[1], y.region[3]])
    for poly, a, b, _ in y.guards:
        if np.all(poly.min(0) < hi) and np.all(poly.max(0) > lo):
            free &= ~(inpoly(poly, y.X, y.Z) & (y.H > a) & (y.H < b))
    free &= ~((y.X > 6) & (y.X < 32) & (y.Z > -54) & (y.Z < -17))
    gap = ndimage.distance_transform_edt(ndimage.binary_closing(free, np.ones((2, 2))) & y.walk) * y.STEP
    gap = np.where(y.room > 1.7, gap, 0)
    for go in range(8):
        told = (np.hypot(y.X - 31.5, y.Z + 68) < 2.0) & (gap > 1.7)
        k = int(np.argmax(np.minimum(gap, 3.2) + r.uniform(0, 0.15, gap.shape) + 5.0 * told))
        x, z, wide = float(y.X.flat[k]), float(y.Z.flat[k]), float(min(3.2, gap.flat[k]))
        if wide < 1.7:
            y.say(f"no room for a ward fire, widest {gap.max():.1f} m")
            return
        men = int(round(math.pi * wide * wide * 0.7))
        with y.group("the reserve waits at a fire", "ready to go where the wall is weakest", who="men of the reserve", men=men):
            fire = y.put("firepit", x, z, None, r=r, wander=0.3, tries=16)
            if fire is None:
                gap[np.hypot(y.X - x, y.Z - z) < 0.9] = 0
                continue
            for name, a, d in (("spears", r.uniform(0, TAU), wide - 0.45), ("log", r.uniform(0, TAU), 1.4)):
                y.put(name, x + math.cos(a) * d, z + math.sin(a) * d, math.atan2(math.cos(a), math.sin(a)), r=r, wander=0.4, tries=12)
        h = y.level(x, z)
        y.clear([(x + math.cos(a) * wide, z + math.sin(a) * wide) for a in np.arange(0, TAU, TAU / 14)], h - 1.0, h + 2.2, "men at a fire")
        y.busy |= np.hypot(y.X - x, y.Z - z) < wide
        y.say(f"ward fire at ({x:.1f}, {z:.1f}), height {h:.2f}, free radius {wide:.1f}, {men} men")
        return
    y.say("no level place for a ward fire")


def tally(y, start):
    count = {}
    for q in y.puts[start:]:
        if q is not None:
            count[q.form.base] = count.get(q.form.base, 0) + 1
    y.say("outdoors:", ", ".join(f"{n} {k}" for n, k in sorted(count.items(), key=lambda e: -e[1])))


def all(y):
    if not y.walk.any():
        return
    from walls import scaffolds
    start = len(y.puts)
    strips(y)
    y.refresh()
    secondline(y)
    scaffolds(y)
    firelane(y)
    y.refresh()
    wells(y)
    fires(y)
    laid = plan(y)
    posts(y)
    scenes(y)
    small(y)
    fronts(y)
    fill(y, laid)
    runs(y, 7 if y.core is None or y.WARDS[y.core] != "keep" else 2)
    lights(y)
    hung(y)
    litter(y)
    trodden(y)
    orphans(y)
    tally(y, start)
