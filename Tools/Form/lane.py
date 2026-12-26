import json, math, os, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
LANE = [(29.6, 10.2, -18.5), (29.6, 12.8, -29.2), (29.5, 12.85, -30.5), (29.4, 12.9, -31.6), (27.9, None, -35.5), (27.8, 17.0, -40.3), (28.0, 17.0, -43.5)]
RIB = [(6.5, -54), (7.2, -50), (8.5, -46.8), (11.8, -42.6), (13, -40.6), (14.5, -37.5), (17.5, -34.3), (21, -31.6), (23, -29.6), (26.6, -29.6), (26, -33), (25.4, -37), (25.3, -41.2), (23, -42.9), (20.5, -45.2), (17, -48.5), (15.6, -52), (15, -54)]
LADDER = [(23.88, 17.14, -47.66), (23.92, 17.14, -47.16), (24.2, 21.78, -44.02), (25.37, 21.78, -43.78), (25.46, 21.78, -42.78)]
SHELF = [(8.8, -46.9), (12, -44.6), (15.5, -42.8), (18.5, -40.8)]
WIDE, RISES, SWELL = 3.2, 22, 0.2

def along(q, step=0.02):
    q = np.array(q, float); return np.concatenate([a + (b - a) * np.linspace(0, 1, max(2, int(np.hypot(*(b - a)) / step)))[:, None] for a, b in zip(q, q[1:])])

def apart(a, b):
    a, b = along(a), along(b); return min(np.hypot(*(b - p).T).min() for p in a)

def inside(p, ring):
    x, z = p; hit = False
    for (a, b), (c, d) in zip(ring, ring[1:] + ring[:1]):
        if (b > z) != (d > z) and x < (c - a) * (z - b) / (d - b) + a: hit = not hit
    return hit

def main():
    flat = lambda q: [(a[0], a[-1]) for a in q]
    lane = flat(LANE); rib = RIB + RIB[:1]; half = WIDE / 2 / math.cos(math.radians(11)); stairs = along(flat(LANE[3:6]), 0.005); run = np.r_[0, np.cumsum(np.hypot(*np.diff(stairs, axis=0).T))]; fail = []
    def say(name, value, least):
        ok = value >= least; fail.extend([] if ok else [name]); print(f"{'ok  ' if ok else 'FAIL'} {name}: {value:.2f}, at least {least}")
    say("rib at its outline to the lane edge", apart(rib, lane) - half, 0.25 + SWELL); say("rib swollen by its limit to the lane edge", apart(rib, lane) - half - SWELL, 0.25)
    say("rib swollen to the guard's ladder and its head", apart(rib, flat(LADDER[:3])) - 0.35 - SWELL, 0.6)
    say("guard's way to the lane at yard height", apart(flat(LADDER[:2]), lane) - 0.35 - half, 1.0)
    say("shelf stair inside the rib, from its foot on", np.mean([inside(p, RIB) for p in along(SHELF[1:])]), 0.99)
    rise, tread = (LANE[5][1] - LANE[3][1]) / RISES, run[-1] / (RISES - 1); say("tread", tread, 0.35); say("0.20 minus the rise", 0.20 - rise, 0.0); print(f"     {RISES} rises of {rise:.3f}, treads {tread:.3f}, {run[-1]:.2f} m")
    steps = [(*[round(float(c), 3) for c in stairs[np.searchsorted(run, k * tread - 1e-6).clip(0, len(stairs) - 1)]], round(LANE[3][1] + (k + 1) * rise, 3)) for k in range(RISES)]
    eye = np.array([28.0, 23.05, -41.4]); mark = np.array([29.4, 12.9 + 1.4, -31.4]); d = mark - eye; down = math.degrees(math.atan2(-d[1], math.hypot(d[0], d[2]))); outer = eye + d * 0.5 / math.hypot(d[0], d[2])
    print(f"     sight from the watch loop to a man inside the gate: {down:.1f} degrees down, sill at the outer face not above {outer[1] - 0.1:.2f}")
    least = min(((eye + d * t)[1] - next((s[2] for s in reversed(steps) if s[1] >= (eye + d * t)[2]), 12.9)) for t in np.linspace(0.06, 0.95, 60)); say("that sight line over the steps", least, 1.2)
    json.dump(dict(lane=[[a, b, c] for a, b, c in LANE], width=WIDE, clear_height=2.6, rib=RIB, rib_swell_toward_lane=SWELL, rib_swell_elsewhere=0.8, steps=[dict(x=a, z=b, top=c) for a, b, c in steps], ladder=LADDER, loop=dict(at=[28.0, 22.5, -40.9], eye=eye.tolist(), mark=mark.tolist(), down=round(down, 1)), arch=dict(at=[28.0, 17.0, -41.8], width=3.2), gate=dict(at=[29.5, 12.85, -30.5], width=3.0, height=3.0)), open(sys.argv[1], "w"), indent=1)
    print("FAILED: " + ", ".join(fail) if fail else "PASSED")

main()
