#!/bin/zsh
set -u
cd "${0:A:h:h}"
[ $# -ge 1 ] || { echo "usage: Tools/pop.sh planted | <view>:<far>-<near> | <view>:lens  [app]   (needs Build/Perf/probe.dylib; one part at a time, about a minute)"; exit 64; }
app=${2:-Build/Integration/vesper}
out=$PWD/Build/Perf/pop/$(date +%m%d-%H%M%S)-${1//[:]/-}; mkdir -p $out
timeout 10 python3 Tools/perf/crawls.py $1 $out/pop.plan || exit 1
cp $app $out/vesper
LIMIT=${LIMIT:-110} Tools/render.sh picture env DYLD_INSERT_LIBRARIES=$PWD/Build/Perf/probe.dylib PROBE_POP=1 PROBE_SHOTS=$out PROBE_PLAN=$out/pop.plan PROBE_OUT=$out/pop.json PROBE_SEED=${SEED:-7} \
  SWIFT_DETERMINISTIC_HASHING=1 $out/vesper --smoke --siege --minute=${MINUTE:-24} > $out/pop.log 2>&1
code=$?
rm -f $out/vesper
grep -q 'probe done' $out/pop.log || { echo "stopped early, exit $code"; tail -5 $out/pop.log; }
echo $out
if [ $1 = planted ]; then Build/Form/venv/bin/python Tools/perf/pop.py --planted $out; else Build/Form/venv/bin/python Tools/perf/pop.py $out/*.pop; fi | tee $out/found.txt
