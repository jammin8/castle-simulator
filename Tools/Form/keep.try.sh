#!/bin/bash
set -eu
views="$1"; near="${2:-}"; mode="${3:-clay}"; side="${4:-left}"; width="${5:-1100}"
if [ "$near" = none ]; then :; else
python Tools/Form/world.py keep ${near:+--near $near} --box=-34,36,-100,-44 2>&1 | grep -v '^$' | tail -12
python Tools/Form/keep.whole.py Build/Form/try/keep
fi
mkdir -p Build/Form/try/look
[ look -nt Tools/Form/keep.look.cpp ] || g++ -O3 -march=native -std=c++17 -pthread Tools/Form/keep.look.cpp -o look
./look Build/Form/try/keep-whole.vmsh Tools/Form/keep.views Build/Form/try/look "$views" "$mode" "$side" "$width"
