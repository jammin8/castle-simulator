#!/bin/bash
cd ~/.t3/scratch/vesper-form/scans
py/bin/python -I - "$@" <<'P'
import subprocess, sys
import numpy as np
from PIL import Image, ImageDraw
s = Image.new("RGB", (4 * 620, (len(sys.argv) + 2) // 4 * 480), "white")
for k, i in enumerate(sys.argv[1:]):
    with open(f"try/g-{i}.vmsh", "rb") as f:
        f.read(4)
        n = np.frombuffer(f.read(8), "<u4")
        p = np.frombuffer(f.read(int(n[0]) * 24), "<f8").reshape(-1, 3)
    m, w = np.median(p, 0), np.percentile(np.abs(p - np.median(p, 0)), 97)
    e = m + w * np.array([0.9, 1.3, 1.6])
    subprocess.run(["bin/view", "shot", f"try/g-{i}.vmsh", "v fly " + " ".join(f"{x:.3f}" for x in [*e, *m]) + " 50 sun=left", "--clay", "--man", "no", "--size", "900x700", "--threads", "3", "-o", f"try/g-{i}.png"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    s.paste(Image.open(f"try/g-{i}.png").convert("RGB").resize((600, 460)), (k % 4 * 620, k // 4 * 480 + 14))
    ImageDraw.Draw(s).text((k % 4 * 620, k // 4 * 480), i, fill=0)
s.save("try/peek.png")
P
