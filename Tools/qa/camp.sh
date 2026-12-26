#!/bin/zsh
set -u
cd "${0:A:h:h:h}"
n=$1
[ -n "${VESPER_QUIET:-}" ] || exec Tools/quiet.sh zsh Tools/qa/camp.sh $n
mkdir -p Build/QA/$n/logs
k=0
for w in with without with; do
  k=$((k + 1)); a=(); [ $w = without ] && a=(--without=Camp)
  log=Build/QA/$n/logs/camp-$k-$w.txt
  QA_LANE=1 LIMIT=70 Tools/render.sh time Build/QA/$n/plain/qa steady --siege $a > $log 2>&1
  echo "$w camp: exit $? $(grep -h '^STEADY' $log), load$(sysctl -n vm.loadavg | tr -d '{}')"
done
