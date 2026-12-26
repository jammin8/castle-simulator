#!/bin/zsh
cd "${0:A:h:h:h}"
[ -x "${1:-}" ] && [ -n "${2:-}" ] || { echo "usage: Tools/quiet.sh Tools/perf/torches.sh <program> <folder>   (the program reads TORCHES from its environment in every picture)"; exit 64; }
V=$1; D=$2; mkdir -p $D
/usr/bin/python3 - $D/torches.plan <<'P'
import json, sys
melee = [-33.7768669128418, -18.933460235595703, 1.3, 1.96, 0.16, 8.0]
out = [{"name": "warm", "pose": [0, 0, 2, 0, 0.7, 190], "settle": 2.0, "seconds": 0.3, "set": []}]
for n in (24, 12, 0): out.append({"name": "wake %d" % n, "pose": melee, "settle": 1.0, "seconds": 0.15, "set": ["stay:TORCHES:%d" % n]})
for r in (1, 2, 3):
    for n in (12, 24):
        out.append({"name": "base %d %d" % (r, n), "pose": melee, "settle": 1.0, "seconds": 0.7, "set": ["stay:TORCHES:0"], "shot": r == 1})
        out.append({"name": "torches %d, %d" % (n, r), "pose": melee, "settle": 1.0, "seconds": 0.7, "set": ["stay:TORCHES:%d" % n], "shot": r == 1})
out.append({"name": "base end", "pose": melee, "settle": 1.0, "seconds": 0.7, "set": ["stay:TORCHES:0"]})
json.dump(out, open(sys.argv[1], "w"))
P
for r in 1 2 3; do
mkdir -p $D/$r
timeout -k 3 55 env DYLD_INSERT_LIBRARIES=$PWD/Build/Perf/probe.dylib PROBE_PLAN=$D/torches.plan PROBE_OUT=$D/$r/out.json PROBE_SHOTS=$D/$r PROBE_SEED=7 SWIFT_DETERMINISTIC_HASHING=1 $V --smoke --siege --seed=7 --minute=26 > $D/$r/log 2>&1
echo "start $r exit $? $(date +%T)"
[ -s $D/$r/out.json ] && /usr/bin/python3 Tools/perf/table.py $D/$r/out.json || tail -3 $D/$r/log
done
