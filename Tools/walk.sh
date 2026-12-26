#!/bin/zsh
set -eu
cd "${0:A:h:h}"
from="${1:-now}"; name="${from:t}"; mkdir -p Build/Form/walk
mkdir -p Build/Dell/walk
files=(Sources/Going.swift Tools/Form/walk.swift Build/Form/ways.json Build/Form/plan.json Build/Form/water.json)
for f in ground.f32 ground-kind.u8 world.ways inner.f32 inner-kind.u8 inner-hard.u8; do [ -f "Build/Form/$from/$f" ] && files+=("Build/Form/$from/$f"); done
[[ "$from" != round-* ]] && files+=(Build/Form/try/*.ways(N))
Tools/dell.sh walk "if [ ! -x walk ] || [ Sources/Going.swift -nt walk ] || [ Tools/Form/walk.swift -nt walk ]; then swiftc -O -parse-as-library -o walk Sources/Going.swift Tools/Form/walk.swift; fi; ./walk Build/Form/$from Build/Form out/$name.json" "${files[@]}"
cp "Build/Dell/walk/$name.json" "Build/Form/walk/$name.json"
