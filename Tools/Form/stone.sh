#!/bin/bash
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
out="${1:-$here/../../Build/Form/tool}"
mkdir -p "$out"
cd "$here"
for f in engine offset rectclip triangulation; do
  o="$out/clipper.$f.o"
  [ -f "$o" ] && [ "$o" -nt "clipper2/clipper.$f.cpp" ] || clang++ -std=c++17 -O2 -I. -c "clipper2/clipper.$f.cpp" -o "$o"
done
if [ ! -f "$out/stone" ] || [ stone.cpp -nt "$out/stone" ] || [ stone.hpp -nt "$out/stone" ] || [ net.hpp -nt "$out/stone" ]; then
  clang++ -std=c++17 -O2 -I. stone.cpp "$out"/clipper.*.o -o "$out/stone.new" -pthread
  mv "$out/stone.new" "$out/stone"
fi
