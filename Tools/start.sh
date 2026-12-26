#!/bin/zsh
set -u
[ $# -ge 1 ] && [ -x "$1" ] || { echo "usage: Tools/start.sh <path to vesper>   (starts Watch, Attack and Defend from the menu as a player does; exit 0 only if all three reach the battle)   FULL=1: the same in full screen, then Continue in a new launch; it needs the screen for about 90 s"; exit 64; }
root="${0:A:h:h}" game="${1:A}"
grep -q "start FAULT" "$game" || { echo "start FAULT: $game does not know --start (Build/Patches/main-start.patch is missing)"; exit 2; }
if [ -n "${FULL:-}" ]; then
  grep -q "is not in full screen" "$game" || { echo "start FAULT: $game does not know --start-full (Build/Patches/start-full.patch is missing)"; exit 2; }
  if [ "$FULL" = 1 ]; then
    kept=$(mktemp -d -t vesper-kept)/night.json
    FULL=three KEPT=$kept "$0" "$game" && FULL=on KEPT=$kept LOG=${LOG:+$LOG-on} "$0" "$game"
    code=$?; rm -f "$kept"; exit $code
  fi
fi
set -- --start; good='^start OK: 3 of 3'
[ "${FULL:-}" = three ] && set -- --start --start-full --kept=$KEPT
[ "${FULL:-}" = on ] && { set -- --start --start-full --start-on --kept=$KEPT; good='^start OK: Continue'; }
log=${LOG:-$(mktemp -t vesper-start)} reports=~/Library/Logs/DiagnosticReports name="${game:t}"
mark=$(mktemp -t vesper-mark); trap 'rm -f "$mark"' EXIT
OS_ACTIVITY_DT_MODE=1 LIMIT=${LIMIT:-150} "$root/Tools/render.sh" picture zsh -c 'echo $$ > "$1"; shift; exec "$@"' start "$mark" "$game" --siege "$@" --seed=${SEED:-7} > "$log" 2>&1
code=$?
crash() { find $reports -maxdepth 1 -name "$name-*.ips" -newer "$mark" -exec grep -lE "\"pid\" : $(<"$mark")," {} + 2>/dev/null | head -1; }
[ $code = 76 ] && { echo "start NOT RUN: the picture line turned this old build away (KEEP=1 lets it run)"; exit 76; }
report=$(crash)
if [ $code != 0 ] && [ $code != 1 ] && [ $code != 124 ] && [ $code != 137 ]; then for i in {1..30}; do [ -n "$report" ] && break; sleep 0.5; report=$(crash); done; fi
bad=$(grep -m1 -E 'start FAULT|Fatal error|(^|[^a-z])lacks |Compiler error while building render pipeline|no pipeline state|failed compiling shader|program_source:.*error:|NOT SOLID' "$log" | cut -c1-300)
if [ $code = 0 ] && [ -z "$bad$report" ] && grep -q "$good" "$log"; then grep '^start ' "$log"; exit 0; fi
if [ -n "$report" ]; then
  python3 - "$report" <<'P'
import json, sys
t = open(sys.argv[1]).read(); d = json.loads(t[t.index("\n") + 1:])
f = d["threads"][d["faultingThread"]]["frames"]
print("start FAULT: crash", d["exception"].get("signal"), "in", next((x["symbol"] for x in f if x.get("symbol")), "?"), "report", sys.argv[1])
P
fi
[ -n "$bad" ] && echo "$bad"
[ -z "$bad$report" ] && { [ $code = 124 ] && echo "start FAULT: not finished after ${LIMIT:-150} s" || echo "start FAULT: exit $code without a finished run"; }
echo "last step: $(grep '^start ' "$log" | tail -1)"; echo "log $log"
exit 1
