#!/bin/zsh
[ -n "$1" ] || { echo "usage: Tools/burning.sh <picture folder>...   share of flame-coloured points in barn.png; 10 % or more: the fire is drawn"; exit 64; }
cd ${0:A:h:h}
Build/Form/venv/bin/python - "$@" <<'P'
import sys
from PIL import Image
import numpy as np
bad = 0
for d in sys.argv[1:]:
    a = np.asarray(Image.open(d + '/barn.png').convert('RGB')).astype(float)
    h, w = a.shape[:2]
    c = a[:int(.7 * h), int(.2 * w):int(.8 * w)]
    share = 100 * ((c[..., 0] > 200) & (c[..., 0] - c[..., 2] > 60)).mean()
    print(f'{share:5.1f} %', 'fire' if share >= 10 else 'NO FIRE', d)
    bad += share < 10
sys.exit(1 if bad else 0)
P
