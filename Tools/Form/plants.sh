#!/bin/zsh
set -eu
cd "${0:A:h:h:h}"
what="${1:-settle}"
make='mkdir -p bin ground Build/Form/try/plants; cp Build/Form/now/*.f32 Build/Form/now/*.u8 ground/; g++ -std=c++20 -O2 -o bin/place Tools/Form/plants.cpp -lpthread; export FORM_THREADS=4 PLANT_SPAN='"${PLANT_SPAN:-1020}"'; T=Build/Form/try/plants;'
case "$what" in
  grow) Tools/far.sh plants "$make ./bin/place ground Build/Form/plan.json \$T; python Tools/Form/plants_check.py ground \$T" ;;
  settle) Tools/far.sh plants "$make ./bin/place ground Build/Form/plan.json \$T 7 settle; python Tools/Form/plants_check.py ground \$T" ;;
  check) Tools/far.sh plants "python Tools/Form/plants_check.py ground Build/Form/try/plants" ;;
  *) echo "usage: Tools/Form/plants.sh grow|settle|check"; exit 64 ;;
esac
for f in plants.bin plants.json thickets.json cover.rgba8; do cp Build/Form/try/plants/$f Build/Form/$f; done
