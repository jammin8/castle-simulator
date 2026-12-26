import sys; sys.path.insert(0,'Tools/Form'); sys.path.insert(0,'Tools/Form/parts')
import importlib.util
from world import *
s=importlib.util.spec_from_file_location("k","Tools/Form/parts/keep.py"); k=importlib.util.module_from_spec(s); s.loader.exec_module(k)
q=k.Keep(World()); print(q.seat([(-18.4,10.3,-79.3),(-16.1,13,-79.3),(0,17,-59.5),(-9.2,17,-82.15),(12.6,17,-76.5),(-17.5,17,-64)]).round(2))
