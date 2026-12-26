#!/bin/bash
n=$1; T=Build/Form/try/trees; mkdir -p $T bin; rm -f $T/*.png $T/*.ppm Build/Form/try/dump-*; export FORM_THREADS=3
g++ -std=c++20 -O2 -o bin/tree Tools/Form/treeview.cpp -lpthread || exit 1
export n T; xargs -P 5 -I{} bash -c "{}" < <(grep -v "^#" Tools/Form/tree_quick.txt)
python - <<Y
import glob, os
from PIL import Image
for f in glob.glob("$T/$n-*.ppm"): Image.open(f).save(f[:-3]+"png")
Y
sed -n 's/^#pair //p' Tools/Form/tree_quick.txt | while read -r p; do eval "python Tools/Form/tree_pair.py $p"; done
rm -f $T/*.ppm
