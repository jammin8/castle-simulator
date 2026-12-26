#!/bin/zsh
set -eu
root="${0:A:h:h}"
cd "$root"
case "${1:-}" in -h|--help) echo "usage: Tools/night.sh [seed] [speed] [watch|attack|defend|both] [more switches]"; exit 0 ;; esac
seed="${1:-1}"; speed="${2:-16}"; seat="${3:-watch}"
[ $# -gt 3 ] && shift 3 || shift $#
app="${GREY_APP:-Build/Night/bin/night}"
world="${GREY_WORLD:-$(ls -d Build/Form/round-*(Nn) | while read -r f; do [ -f "$f/world.vmsh" ] && [ -f "$f/plan.json" ] && echo "$f"; done | tail -1)}"
[ "$seat" = both ] && seats=(attack defend) || seats=("$seat")
if [ -z "${GREY_APP:-}" ] && [ -z "${GREY_BUILT:-}" ]; then
  Tools/app.sh Build/Night/bin Sources/Grey.swift Sources/GreyPart.swift Tests/nightcheck.swift --with "Site Routes Siege Stage Crowd Sight Weather Director Cameraman Flight" --name night
fi
for s in $seats; do
  out="Build/Night/${world:t}-seed$seed-$s-${speed}x"
  timeout -k 5 ${LIMIT:-1500} nice "$app" --grey --night=$seed --speed=$speed --seat=$s --world="$world" --out="$out" "$@"
  echo "$out"
done
