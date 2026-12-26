from world import *

def build(w):
    leg = legs(0)[1]; r = w.rng("example")
    foot = w.ground.lowest([leg.at(s, 2.2) for s in np.linspace(0, leg.length, 9)]) - 3
    w.add(slab(leg, 0, leg.length, foot, leg.walk, -leg.thick / 2, leg.thick / 2 + 0.6, top_outer=leg.thick / 2), dict(side="wall_face", top="wall_top"), "wall/0/1")
    gate = plan.GATES[0]
    w.cut(arch(gate["at"], leg.out, gate["width"], gate["height"], leg.thick + 4, gate["sill"]), "opening", "gate/0")
    w.place("gate", "West gate", (gate["at"][0], gate["sill"], gate["at"][1]), leg.out, (gate["width"], gate["height"]))
    s = 0.0
    while s < leg.length - 1.2:
        wide = r.uniform(1.2, 1.8); w.add(slab(leg, s, min(s + wide, leg.length), leg.walk - 0.05, leg.walk + 1.9 + r.uniform(-0.05, 0.05), leg.thick / 2 - 0.55, leg.thick / 2), dict(side="wall_face", top="wall_top"), "wall/0/1"); s += wide + r.uniform(0.6, 0.9)
