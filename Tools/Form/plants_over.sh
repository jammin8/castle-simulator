#!/bin/bash
set -eu
round=$1; bin=$2; out=$3; shift 3
cp "$round/views.txt" views.txt; cp "$round/views.txt" Build/Form/views.txt
g++ -std=c++20 -O2 -o bin/plantmesh Tools/Form/plantmesh.cpp -lpthread
for v in "$@"; do
  eye=$(python - "$round" "$v" <<'P'
import sys, numpy as np
r, v = sys.argv[1:3]
for l in open(r + "/views.txt"):
    w = l.split()
    if len(w) > 7 and w[0] == v and w[1] in ("fly", "stand"):
        x, z = float(w[2]), float(w[4])
        if w[1] == "stand":
            h = np.memmap(r + "/top.f32", "<f4", "r").reshape(2305, 2049); y = (h[int((z + 312) * 4), int((x + 256) * 4)] if w[3] == "-" else float(w[3])) + 1.65
        else: y = float(w[3])
        print(x, y, z); break
else: sys.exit("no such view: " + v)
P
)
  ./bin/plantmesh "$bin" "$round/world.vmsh" over.vmsh $eye
  ~/.t3/scratch/vesper-form/scans/bin/view shot over.vmsh "$v" -o "$out/over-$v.png"
  ~/.t3/scratch/vesper-form/scans/bin/view shot over.vmsh "$v" --wire -o "$out/over-$v-wire.png"
  rm -f over.vmsh over.vmsh.tree over.tree
done
