from gatekit import *
import importlib

HOUSES = ("crown", "west", "east", "north", "posterns", "ramps", "keepdoors", "decks", "court", "stream", "hatches")


def build(w):
    only = os.environ.get("GATEHOUSES", "")
    first = len(w.copies)
    for name in only.split(",") if only else HOUSES:
        importlib.import_module("gatehouse." + name).build(w)
    o = importlib.import_module("gatehouse.openings")
    o.rename(w, first)
    if not only: o.places(w)
