#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
views="$1"; mode="${2:-clay}"; side="${3:-left}"; width="${4:-900}"; file="${5:-keep}"; o=Build/Form/try/keepmac
export OMP_NUM_THREADS=3 KEEP_COUNT=1
if [ "$views" = build ]; then
  near="${2:-}"
  Build/Form/venv/bin/python Tools/Form/world.py keep ${near:+--near $near} --box=-34,36,-100,-44 --out $o/keep${near:+-near} 2>&1 | tail -${3:-30}
  Build/Form/venv/bin/python Tools/Form/keep.whole.py $o/keep${near:+-near}
else
  [ $o/look -nt Tools/Form/keep.look.cpp ] || clang++ -O3 -march=native -std=c++17 -pthread Tools/Form/keep.look.cpp -o $o/look
  p=$o; [ "$file" = keep ] || p=$o/$file; mkdir -p $p "${KEEP_OUT:-$p}"
  $o/look $o/$file-whole.vmsh "${KEEP_VIEWS:-Tools/Form/keep.views}" "${KEEP_OUT:-$p}" "$views" "$mode" "$side" "$width"
fi
