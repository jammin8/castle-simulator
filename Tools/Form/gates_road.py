import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import world as w, plan
from gatekit import Gate
W = w.World(); W.part = "gates"
for i in plan.GATES:
    g = Gate(W, i)
    print(i, g.q["name"], "ground minus sill in the middle:", " ".join(f"{d}:{g.ground(0, d):.2f}" for d in (-12, -9, -7, -5, -3.5, 0, 3, 4, 5, 6, 8, 10, 12, 15)))
    for s in (-9, -6, 6, 9): print("    at s", s, " ".join(f"{d}:{g.ground(s, d):.2f}" for d in (-6, -3, 3, 5, 8, 12)))
