import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cast import *

def neutral(people):
    v = shape({**BODY[people]})
    h = shape(macro(.3, .6, .45))
    H = heads(v)[5]; h = h - heads(h)[5] + H
    W = rig()[1]
    w = np.clip(W[:, 5] + .35 * W[:, 4], 0, 1)[:, None]
    return v * (1 - w) + h * w

if __name__ == "__main__":
    _, _, faces, _, groups = base()
    F = np.array([f if len(f) == 4 else f + [f[-1]] for f, g in zip(faces, groups) if g == "body"])
    BUILDS["men"] = (1,) * 7
    out = {p: fit(neutral(p), p) for p in PEOPLES}
    np.savez(HOME + "/work/body.npz", faces=F, weights=rig()[1], **out)
    for p in PEOPLES:
        b = out[p][base_body()]
        print(p, b.min(0).round(3), b.max(0).round(3))
