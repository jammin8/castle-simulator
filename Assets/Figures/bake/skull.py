import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cast import *
from people import *
W = rig()[1]; d = rig()[0]; EY = [d["joints"][d["bones"][f"eye.{s}"]["head"]] for s in "LR"]
_, _, F, _, G = base(); body = np.unique(np.concatenate([np.array(f) for f, g in zip(F, G) if g == "body"])); ears = np.unique(np.concatenate([target(f"ears/{s}-ear-scale-incr")[0] for s in "lr"]))
hold = np.zeros(len(W), bool); hold[body] = 1; hold[ears] = 0; hold &= W[:, 5] > .6; allv = {}
for p in PEOPLES:
    R = []
    for k in range(10):
        v = person(p, k)[0]; e = (v[EY[0]].mean(0) + v[EY[1]].mean(0)) / 2; q = v[hold] - e; s = 1.76 / 17 * BUILDS[p][6] * 1000
        top = q[:, 1].max(); up = q[(q[:, 1] > .25)]; w = np.ptp(up[:, 0]); dp = np.ptp(up[:, 2]); hi = q[q[:, 1] > top * .80]; face = -q[q[:, 2] > -.4][:, 1].min()
        eye = v[EY[0]].mean(0); R.append((top * s, w * s, dp * s, np.ptp(hi[:, 0]) / w, face * s, np.linalg.norm(v[EY[0]].mean(0) - v[EY[1]].mean(0)) * s))
    R = np.array(R); m = R.mean(0); print(p, "mean top width depth crownshare chin eyes", m.round(2), "worst off %", (np.abs(R / m - 1).max(0) * 100).round(0), flush=True)
