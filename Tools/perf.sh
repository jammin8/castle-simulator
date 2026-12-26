#!/bin/zsh
set -u
root="${0:A:h:h}"
cd "$root"
mode=all; app=Build/Integration/vesper; minute=24; seed=7; tag=""; lane=${LANE:-time}
while [ $# -gt 0 ]; do
  case "$1" in
    views|tests|ticks|parts|torch|lamps|copies|battle|all|plan) mode="$1"; [ "$1" = plan ] && { shift; custom="$1"; } ;;
    --app=*) app="${1#*=}" ;;
    --minute=*) minute="${1#*=}" ;;
    --seed=*) seed="${1#*=}" ;;
    --tag=*) tag="${1#*=}" ;;
    *) echo "usage: Tools/perf.sh [views|tests|ticks|parts|copies|battle|all|plan <file>] [--app=path] [--minute=24] [--seed=7] [--tag=name]"; exit 64 ;;
  esac
  shift
done
probe=Build/Perf/probe.dylib
if [ ! -f $probe ] || [ Tools/perf/probe.mm -nt $probe ]; then
  [ -n "${VESPER_QUIET:-}" ] && { echo 'the probe is older than its source: compile it before the quiet window'; exit 1; }
  mkdir -p Build/Perf
  Tools/compile.sh xcrun clang++ -std=c++20 -fobjc-arc -O2 -dynamiclib -target arm64-apple-macosx15.0 Tools/perf/probe.mm -o $probe.new \
    -framework Cocoa -framework SceneKit -framework Metal -framework QuartzCore -framework IOKit || exit 1
  mv $probe.new $probe
fi
stamp=$(date +%m%d-%H%M%S)${tag:+-$tag}
out=$root/Build/Perf/$stamp
mkdir -p $out
cp -c $app $out/vesper
shasum $out/vesper | cut -c1-10 > $out/build
run() {
  held=(Tools/render.sh $lane); [ $lane = held ] && held=(timeout -k 5 ${LIMIT:-150})
  LIMIT=${LIMIT:-150} $held env DYLD_INSERT_LIBRARIES=$root/$probe PROBE_PLAN=$2 PROBE_OUT=$out/$1.json PROBE_SEED=$seed ${=PROBE_ENV:-} \
    SWIFT_DETERMINISTIC_HASHING=1 $out/vesper --smoke --siege --minute=$minute ${=MORE:-} > $out/$1.log 2>&1
  code=$?
  [ -s $out/$1.json ] || { echo "$1 failed, exit $code"; tail -15 $out/$1.log; rm -f $out/vesper; exit 1; }
  grep -q 'probe done' $out/$1.log || echo "$1 stopped early, exit $code; the finished steps are below" 
}
python3 Tools/perf/plans.py $out || exit 1
case $mode in
  views) run views $out/views.plan; files=($out/views.json) ;;
  tests) run tests $out/tests.plan; files=($out/tests.json) ;;
  ticks) run ticks $out/ticks.plan; files=($out/ticks.json) ;;
  parts|torch|lamps) mkdir -p $out/shots; lane=picture; PROBE_ENV="PROBE_SHOTS=$out/shots"; run $mode $out/$mode.plan; files=($out/$mode.json) ;;
  copies) run copies $out/copies.plan; files=($out/copies.json); grep 'probe copies' $out/copies.log ;;
  battle) run battle $out/battle.plan; files=($out/battle.json) ;;
  all) run views $out/views.plan; run battle $out/battle.plan; files=($out/views.json $out/battle.json) ;;
  plan) run custom "$custom"; files=($out/custom.json) ;;
esac
rm -f $out/vesper
echo "build $(cat $out/build), minute $minute, seed $seed, $out" | tee $out/table.txt
python3 Tools/perf/table.py $files -p | tee -a $out/table.txt
