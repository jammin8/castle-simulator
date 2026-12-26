#!/bin/zsh
root="${0:A:h:h}"
zmodload zsh/datetime zsh/zselect; zmodload -F zsh/stat b:zstat
fresh() { local -a at; zstat -A at +mtime "$1" 2>/dev/null && (( EPOCHSECONDS - at[1] < $2 )) }
log() { printf '%d\t%d\t%d\t%d\t%d\t%d\t%s\n' $EPOCHSECONDS $1 $(($2 - came)) $((EPOCHSECONDS - $2)) $3 $((1 - $4)) "${${(j: :)@[5,-1]}[1,160]//[$'\n\t']/ }" >> "$root/Build/Cache/pictures.tsv" }
hush() { while [ -z "${VESPER_QUIET:-}" ] && { fresh "$root/Build/QUIET" 60 || fresh "$root/Build/SOON" 60; }; do zselect -t 100; done }
still='[ -z "${VESPER_QUIET:-}" ] && [ -n "$(find "$0" "${0%QUIET}SOON" -mtime -60s 2>/dev/null)" ] && exit 75; '
kind="$1"; shift
if [ -z "${VESPER_OLD:-}" ]; then
  for a in "$@"; do
    [[ "$a" == */* && -f "$a" && -x "$a" ]] && LC_ALL=C grep -q -a 10AlpineLand "$a" && { echo "render.sh: refused, $a is the old castle and valley, which are closed. Read Build/LIVE.md." 1>&2; exit 65; }
  done
fi
turn="$root/Build/Queue/after-time"
hungry() { local f; for f in "$root/Build/Queue/picture"/*(N); do [ "$(<"$f")" = 1 ] && kill -0 ${f##*.} && return 0; done 2>/dev/null; return 1 }
big() { [[ "$*" == *--smoke* || "$*" == *--siege* ]]; }
timely() {
  [ -n "${KEEP:-}${VESPER_QUIET:-}" ] && return 0
  local -a at; zstat -A at +mtime "$root/Build/Keep" 2>/dev/null
  [ "${at[1]:-0}" = "$kept" ] && return 0
  kept=${at[1]:-0}; /usr/bin/python3 "$root/Tools/aged.py" "$@"
  [ $? != 76 ]
}
kept=
limit=${LIMIT:-120}
(( limit > 300 )) && { echo "render.sh: a run may take 300 s, make longer films in parts" 1>&2; limit=300; }
run=(timeout -k 5 $limit "$@")
line="$root/Build/Queue/picture"
case "$kind" in
  time)
    mkdir -p "$root/Build/Cache"; came=$EPOCHSECONDS; note=$(mktemp)
    trap 'rm -f "$note"' EXIT
    trap 'exit 130' INT TERM HUP
    while true; do
      big "$@" && { timely "$@" || exit 76; }
      hush
      while [ -z "${VESPER_QUIET:-}" ] && fresh "$turn" 300 && hungry; do zselect -t 100; done
      lockf -k -s -t 5 "$root/Build/heavy.lock" lockf -k "$root/Build/heavy2.lock" lockf -k "$root/Build/heavy3.lock" zsh -c "$still"'date +%s > "$1"; shift; exec "$@"' "$root/Build/QUIET" "$note" $run
      code=$?; [ $code = 75 ] && [ ! -s "$note" ] || break
    done
    : > "$turn"
    began=$(<"$note"); log 2 ${began:-$EPOCHSECONDS} $code 1 "$@"
    exit $code ;;
  picture)
    mkdir -p "$line" "$root/Build/Cache"; came=$EPOCHSECONDS
    game=0; depth=2; stamp=
    big "$@" && { game=1; depth=1; stamp="$root/Build/Queue/game"; }
    first=1; [ -n "${VESPER_FIRST:-}" ] && /usr/bin/python3 "$root/Tools/app.py" --urgent "$@" && first=0
    mine="$line/$first.$(date +%s).$$"
    echo $game > "$mine"
    trap 'rm -f "$mine"' EXIT
    trap 'exit 130' INT TERM HUP
    ahead() {
      local f
      n=0; games=0
      for f in "$line"/*(N); do
        if ! kill -0 ${f##*.} 2>/dev/null; then rm -f "$f"; continue; fi
        [ "$(<"$f")" = 1 ] && games=1
        [ "$f" = "$mine" ] && break
        [ "$(<"$f")" = $game ] && n=$((n + 1))
      done 2>/dev/null
      [ $games = 1 ] || for f in "$line"/*(N); do [ "$(<"$f")" = 1 ] && games=1; done 2>/dev/null
    }
    roomy() {
      local level=$(sysctl -n kern.memorystatus_level)
      if [ $game = 0 ]; then
        lanes=(heavy2)
        [ $level -ge 35 ] && lanes+=(heavy3)
        [ $games = 0 ] && lanes+=(heavy)
        return 0
      fi
      lanes=(heavy heavy2)
      local last=$(<"$root/Build/Queue/game")
      if [ -n "$last" ] && kill -0 $last; then
        fresh "$root/Build/Queue/game" 20 && return 1
      else
        ps -axo comm= | grep -qE '/vesper[a-z]*$' || return 0
      fi
      [ $level -ge 50 ]
    } 2>/dev/null
    while true; do
      [ $game$first = 11 ] && { timely "$@" || exit 76; }
      hush
      ahead
      if [ $n -lt $depth ] && roomy; then
        for lane in $lanes; do
          began=$EPOCHSECONDS
          lockf -k -s -t 0 "$root/Build/$lane.lock" zsh -c "$still"'[ -n "$2" ] && echo $$ > "$2"; rm -f "$1"; shift 2; exec "$@"' "$root/Build/QUIET" "$mine" "$stamp" $run
          code=$?
          [ $code = 75 ] && continue
          [ $game = 1 ] && [ -e "$turn" ] && { [ -s "$turn" ] && rm -f "$turn" || echo 1 > "$turn"; }
          log $game $began $code $first "$@"
          exit $code
        done
      fi
      zselect -t 70
    done ;;
  *) echo "usage: Tools/render.sh picture|time <command>   (first come first served; only the integration goes ahead; a whole game older than the last trial but one leaves the line with exit 76, unless KEEP=1)"; exit 64 ;;
esac
