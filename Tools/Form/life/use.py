import math
import numpy as np
from kit import SHAPES, rx, rz

USE = {
    "barrel": (0, 1, 2), "cask": (0, 2), "tub": (0, 1), "bucket": (0, 1), "trough": (0, 1), "basket": (0, 1, 4), "sack": (0, 1), "sacks": (0, 1), "crate": (0, 1), "chest": (0,), "jar": (1, 2), "cauldron": (0, 2), "bundle": (0, 2), "bale": (0,), "pot": (0,), "ware": (0, 1),
    "cart": (0, 1, 2), "wagon": (0,), "cart_broken": (0, 1), "barrow": (0, 1), "sledge": (0,), "wheel": (0,),
    "log": (0,), "logs": (0,), "balks": (0, 1), "boards": (0, 1), "board": (0, 1), "firewood": (0, 1, 3), "woodheap": (0,), "block": (0, 1), "sawhorse": (0,), "ladder": (0, 1), "poles": (0,), "table": (0, 1), "bench": (0, 1), "stool": (0, 1),
    "ashlar": (0, 2), "ashlars": (0, 1), "rubble": (0, 1), "sand": (0,), "tools": (0, 1, 2), "lime": (0,), "banker": (0,), "grindstone": (0,), "anvil": (1,), "rope": (0,), "ropehung": (0,), "dung": (0,), "hay": (0, 1), "straw": (0, 1), "sheaf": (0, 1), "chips": (0,),
    "stones": (0, 1, 2), "spears": (1, 2), "shields": (0, 1), "arrows": (0, 2, 3), "brazier": (0,), "torch": (0,), "bracket": (0,), "banner": (0,), "pavise": (0,), "oilpot": (0,), "cheval": (0,), "basketwork": (0,), "cover": (0,), "horn": (0,), "hides": (0,), "saddles": (0,),
    "awning": (0, 1), "leanto": (0, 1), "stall": (0, 1), "hurdle": (0, 1, 3), "rail": (0,), "tent": (0, 1), "sling": (0, 1), "scaffold": (1, 2), "crane": (0,), "hoist": (0,), "shedroof": (0,), "privy": (0,), "henhut": (0,), "dryrack": (0,), "washing": (0, 2), "oven": (0,), "gangway": (0,), "door": (0,), "bier": (0,), "firepit": (0,),
    "bed": (0, 1), "pallet": (0, 2), "shelf": (0,), "loom": (0,), "candles": (0,), "hearthtools": (0,), "chair": (0,), "lectern": (0,),
}


def pose(name, base, turned, use=None, **facts):
    was = SHAPES[base]
    SHAPES[name] = {**{k: q for k, q in was.items() if k not in ("stand",)}, "name": name, "base": base, "turned": np.asarray(turned, float), "module": "pose", "use": use or was["use"], **facts}


def settle():
    if "wheel_flat" in SHAPES:
        return
    for name, facts in SHAPES.items():
        facts["use"] = tuple(v for v in USE[name] if v < facts["count"])
    pose("wheel_flat", "wheel", rx(-math.pi / 2), cover=0.1)
    pose("ladder_flat", "ladder", rx(-math.pi / 2) , cover=0.1)
    pose("barrel_down", "barrel", rx(math.pi / 2), (0, 1), cover=0.5)
    pose("bucket_down", "bucket", rx(1.45), (1,))
    pose("basket_down", "basket", rx(1.35), (1,))
    pose("jar_down", "jar", rx(1.42), (1,))
    pose("stool_down", "stool", rx(1.75))
    pose("bench_down", "bench", rx(1.62))
    pose("crate_end", "crate", rz(math.pi / 2), (0,))
    pose("tub_up", "tub", rx(2.6), (0, 1), cover=0.4)
    pose("board_flat", "board", rx(-math.pi / 2), cover=0.0)
    pose("door_flat", "door", rx(-math.pi / 2), cover=0.1)
    pose("tools_down", "tools", rx(-math.pi / 2), (0, 1, 2), cover=0.0)
    pose("sheaf_down", "sheaf", rx(math.pi / 2), (0,))


def total():
    return sum(len(q["use"]) for q in SHAPES.values() if "base" not in q)
