#!/bin/bash
set -eu
houses="$1"; box="$2"; near="$3"; shift 3
name="g-$(echo "$houses" | tr , -)"
mkdir -p Build/Form/big Build/Form/try
if [ "${BUILD:-1}" = 1 ]; then
  GATEHOUSES="$houses" python Tools/Form/world.py gates ${near:+--near $near} --box="$box" --out "Build/Form/big/$name"
  python -I -c "import sys; sys.path.insert(0,'Tools/Form'); import gates_try; gates_try.shown('Build/Form/big/$name', float('${TURN:-0}') or None)"
fi
view=~/.t3/scratch/vesper-form/scans/bin/view
n=0
for q in "$@"; do
  what="${q%% *}"
  $view shot "Build/Form/big/$name-shown.vmsh" "$q" ${LOOK:---clay} --size ${SIZE:-1200x800} -o "Build/Form/try/$what.png" 2>&1 | tail -1 &
  n=$((n+1)); [ $((n % 3)) = 0 ] && wait
done
wait
