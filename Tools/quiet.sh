#!/bin/zsh
set -u
cd "${0:A:h:h}"
[ $# -ge 1 ] || { echo "usage: Tools/quiet.sh <command>   (everything else on the Mac waits; at most five minutes)"; exit 64; }
[ -n "${VESPER_QUIET:-}" ] && exec "$@"
[ -n "${QUIET_HELD:-}" ] || [[ "$(ps -ww -o command= -p $PPID)" == *lockf\ *quiet.lock\ * ]] || exec env QUIET_HELD=1 lockf -k Build/quiet.lock Tools/quiet.sh "$@"
zmodload zsh/datetime
rest=$(cat Build/.quietnext 2>/dev/null || echo 0)
while (( EPOCHSECONDS < rest )); do sleep 1; done
opened=0
close() { (( opened )) && echo $((EPOCHSECONDS + ${QUIET_REST:-2} * (EPOCHSECONDS - opened))) > Build/.quietnext; kill $beat 2>/dev/null; rm -f Build/QUIET Build/SOON Build/DRAIN Build/.quiet.$$ Build/.soon.$$; }
joining() { [ -n "$(find Build/JOINING -mtime -60s 2>/dev/null)" ]; }
mark() { touch Build/DRAIN; [ -e Build/.soon.$$ ] && touch Build/SOON; [ -e Build/.quiet.$$ ] && touch Build/QUIET; }
mark
( while kill -0 $$ 2>/dev/null; do mark; sleep 15; done ) &
beat=$!
trap close EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
big() { ps -Awwo command= | grep -E '^[^ ]*swift-frontend -frontend -c ' | grep -qv -e ' -primary-file '; }
small() { ls Build/Queue/fast 2>/dev/null | grep -q .; }
began=$SECONDS
while (( SECONDS - began < 600 )) && { big || { (( SECONDS - began < 60 )) && small; }; }; do sleep 1; done
while joining && (( SECONDS - began < 900 )); do sleep 1; done
touch Build/.soon.$$ Build/SOON
until=$((SECONDS + 310))
for l in heavy heavy2 heavy3; do
  left=$((until - SECONDS))
  lockf -k -s -t $((left > 0 ? left : 0)) Build/$l.lock true || { echo "NOT QUIET: a picture or timing still holds $l, nothing measured, ask again"; exit 75; }
done
opened=$EPOCHSECONDS
touch Build/.quiet.$$ Build/QUIET
ended=$((SECONDS + 150))
while (( SECONDS < ended )) && pgrep -q 'swift-frontend|swiftc'; do sleep 1; done
pgrep -q 'swift-frontend|swiftc' && { echo "NOT QUIET: a compiler is still running, nothing measured, ask again"; exit 75; }
sleep 3
echo "quiet after $((SECONDS - began)) s, load $(sysctl -n vm.loadavg)"
VESPER_QUIET=1 timeout -k 5 ${QUIET_LIMIT:-300} "$@"
exit $?
