import math
import numpy as np
import hollow as H
import river as R
from wildkit import *

class Fall:
    def __init__(self, st, k, back, wide, ledges=0.0, pool=None):
        f = st.falls[k]; i = int(round(f["lip"] / .25)); j = min(i + 14, len(st.s) - 1); self.at = np.array([st.x[i], st.z[i]]); t = np.array([st.x[j] - st.x[i], st.z[j] - st.z[i]]); self.t = t / np.hypot(*t); self.l = np.array([self.t[1], -self.t[0]])
        self.top, self.low, self.back, self.wide, self.ledges = f["top"], f["bottom"], back, wide, ledges; self.drop = self.top - self.low; self.half = f["half"]; self.land = f["foot"] - f["lip"]; self.pool = pool or f["pool"]; self.long = min(max(3.4, .8 * f["length"]), self.land + 1.8 + 2.0 * f["half"] + .15 * self.drop); self.seed = 40 + i
    def local(self, a, u, v): return (self.at[0] + self.t[0] * a + self.l[0] * u, self.low + v, self.at[1] + self.t[1] * a + self.l[1] * u)
    def __call__(self, p):
        v0 = p[:, 1] - self.low; q, r, soft = H.rocky(p, self.seed, 2.8, .34); m = H.smooth(.3, 1.4, v0); q = p + (q - p) * m[:, None]; d = q[:, [0, 2]] - self.at; a, u, v = d @ self.t, d @ self.l, q[:, 1] - self.low
        cap = H.smooth(0, 1.5, self.drop - .95 - v); rough = .16 * H.noise(p, 1.7, self.seed) + .07 * H.noise(p, .6, self.seed + 1); rib = self.ledges * H.smooth(.3, .1, soft) * H.smooth(.8, 2, v) * (.4 + .6 * np.abs(r)); recess = cap * self.back * (.42 + .62 * soft) * np.clip(1.12 - (np.abs(u) / (self.wide * 1.7)) ** 2, .3, 1) - rib + rough + .3 * r * (1 - cap) * H.smooth(.3, .8, np.abs(u) / self.half)
        head = -(a + recess); belly = self.wide * np.sqrt(np.clip((a + self.back + .5) / 2.2, .05, 1)) * (1 - .45 * H.smooth(.45 * self.long, self.long, a)); belly = belly - np.maximum(0, .22 * (v - self.drop * .55)) * (v < self.drop) + np.maximum(0, v - self.drop) * .4; side = np.abs(u) - belly - .75 * recess * H.smooth(-.4, .4, a)
        far = ((a - self.land - .2) / (self.long * .58)) ** 2 + (u / (self.wide * .85)) ** 2; bed = -self.pool * np.clip(1 - far, 0, 1) ** .7 - .1 + .12 * H.noise(p, .9, self.seed + 3); shelf = .42 + .12 * H.noise(p, .8, self.seed + 4) - 1.9 * np.maximum((p[:, [0, 2]] - self.at) @ self.t - .05 + .35 * H.noise(p, 1.5, self.seed + 5), 0); bed = np.maximum(bed, shelf * 1.0) if self.back > 1 else bed
        return H.meet(H.rim(p, H.meet(head, side, v - self.drop - 3.2), .7), a - self.long, bed - (p[:, 1] - self.low)) * .9

FALLS = {"vesper": [(1.7, 2.9, .55, None), (2.3, 3.9, .15, 1.9)], "beck": [(1.3, 2.2, .3, None)], "burn": [(1.1, 1.9, .3, None)], "thread": [(.9, 1.5, .5, None)]}

def fall(name, k): return Fall(R.stream(name), k, *FALLS[name][k])

def force(w):
    f = fall("vesper", 1); g = w.rng("force")
    for a, u, size, turn in ((2.6, 3.0, (2.3, .8, 1.6), .5), (3.9, -2.6, (1.7, .75, 1.25), 1.7), (1.3, -3.4, (1.3, .6, .9), .2), (4.9, 2.3, (1.2, .55, .8), 2.4)):
        x, y, z = f.local(a, u, -.35); w.add(H.boulder(g, (x, y - .5, z), size, turn, 0, .1), "boulders", "place/Wallfoot Force")
    x, y, z = f.local(0, 0, f.drop); w.place("fall", "Wallfoot Force", (x, y, z), f.t, (2 * f.half, f.drop)); x, y, z = f.local(-1.2, 0, .45); w.place("alcove", "Behind the water", (x, y, z), f.t, (2.4, 2.2))
