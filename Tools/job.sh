#!/bin/zsh
root="${VESPER_ROOT:-${0:A:h:h}}"
[ $# -ge 1 ] || { echo "usage: Tools/job.sh <command>   (three long scripts at a time on this Mac, a fourth when memory is free; first come first served)"; exit 64; }
[ -n "${VESPER_JOB:-}" ] && exec "$@"
zmodload zsh/datetime zsh/zselect zsh/system; zmodload -F zsh/stat b:zstat
fresh() { local -a at; zstat -A at +mtime "$1" 2>/dev/null && (( EPOCHSECONDS - at[1] < $2 )) }
line="$root/Build/Queue/job"
mkdir -p "$line" "$root/Build/Cache" || exit 1
came=$EPOCHREALTIME; beat=0; told=
mine="$line/$(printf '%017.6f' $came).$$"
trap 'rm -f "$mine"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
while true; do
  (( EPOCHSECONDS - beat >= 20 )) && { beat=$EPOCHSECONDS; : > "$mine"; }
  n=0
  for f in "$line"/*(N); do
    [[ "$f" < "$mine" ]] || break
    if fresh "$f" 120 && kill -0 ${f##*.} 2>/dev/null; then n=$((n + 1)); else rm -f "$f"; fi
  done
  if [ $n = 0 ] && { [ -n "${VESPER_QUIET:-}" ] || ! fresh "$root/Build/QUIET" 60; }; then
    for place in 1 2 3 4; do
      [ $place = 4 ] && [ "$(sysctl -n kern.memorystatus_level)" -lt 50 ] && continue
      lock="$root/Build/job$place.lock"; [ -e "$lock" ] || : >> "$lock"
      zsystem flock -t 0 -e "$lock" 2>/dev/null || continue
      rm -f "$mine"; trap - EXIT INT TERM HUP
      printf '%d\t%.1f\t%d\t%d\t%s\n' $EPOCHSECONDS $((EPOCHREALTIME - came)) $place $$ "${${(j: :)@}[1,200]//[$'\n\t']/ }" >> "$root/Build/Cache/jobs.tsv"
      export VESPER_JOB=$place
      exec nice -n 4 "$@"
    done
  fi
  [ -z "$told" ] && (( EPOCHREALTIME - came > 15 )) && { told=1; echo "waiting for a place for long scripts, $n ahead" 1>&2; }
  zselect -t 100
done
