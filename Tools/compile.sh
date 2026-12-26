#!/bin/zsh
[ -n "${VESPER_LANE:-}" ] && exec "$@"
root="${VESPER_ROOT:-${0:A:h:h}}"
"${0:A:h}/keep.sh" 1>&2
lanes=(door1 door2)
later=${VESPER_FAST:-0}
queue="$root/Build/Queue/full"
if [ -n "${VESPER_SHIP:-}" ]; then lanes=(ship); queue="$root/Build/Queue/ship"
elif [ -n "${VESPER_FAST:-}" ]; then lanes=(fast fast2 fast3); queue="$root/Build/Queue/fast"
elif [ -n "${QUICK:-}" ] || (( ${argv[(I)-typecheck]} )); then lanes=(quick); queue="$root/Build/Queue/quick"; fi
unset QUICK VESPER_FAST VESPER_SHIP
mkdir -p "$queue"
zmodload zsh/datetime zsh/stat
ticket="$queue/$(printf '%017.6f' $((EPOCHREALTIME + later))).$$"
: > "$ticket"
trap 'rm -f "$ticket"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
beat=$EPOCHSECONDS
still() { [ -z "${VESPER_QUIET:-}" ] && [ -e "$root/Build/QUIET" ] && [ $((EPOCHSECONDS - $(zstat +mtime "$root/Build/QUIET" 2>/dev/null || echo 0))) -lt 60 ]; }
drain() { [ -z "${VESPER_QUIET:-}" ] && [ "${queue:t}" = full ] && [ -e "$root/Build/DRAIN" ] && [ $((EPOCHSECONDS - $(zstat +mtime "$root/Build/DRAIN" 2>/dev/null || echo 0))) -lt 60 ]; }
room() {
  case $1 in
    door2) [ $(sysctl -n kern.memorystatus_level) -ge 60 ] ;;
    fast3) [ $(sysctl -n kern.memorystatus_level) -ge 30 ] ;;
  esac
}
while true; do
  first=1
  { still || drain; } && first=0
  for other in "$queue"/*(N); do
    [ $first = 0 ] && break
    [ "$other" = "$ticket" ] && break
    if kill -0 "${other:e}" 2>/dev/null && [ $((EPOCHSECONDS - $(zstat +mtime "$other" 2>/dev/null || echo $EPOCHSECONDS))) -lt 180 ]; then first=0; break; fi
    rm -f "$other"
  done
  if [ $first = 1 ]; then
    for lane in $lanes; do
      room $lane || continue
      VESPER_LANE=$lane lockf -k -s -t 0 "$root/Build/$lane.lock" /bin/sh -c 'rm -f "$0"; exec nice -n 10 "$@"' "$ticket" "$@"
      code=$?
      [ $code = 75 ] && [ -e "$ticket" ] || exit $code
    done
    sleep 0.25
  else
    ahead=("$queue"/*(N))
    if [ ${ahead[(Ie)$ticket]} -gt 8 ]; then sleep 2; else sleep 0.5; fi
  fi
  if (( EPOCHSECONDS - beat > 20 )); then beat=$EPOCHSECONDS; : > "$ticket"; fi
done
