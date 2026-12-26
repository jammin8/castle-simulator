#!/bin/bash
set -eu
mesh="$1"; out="$2"; shift 2
view=Build/Form/tool/view
[ -f "$view" ] && [ "$view" -nt Tools/Form/view.cpp ] || clang++ -std=c++20 -O2 Tools/Form/view.cpp -o "$view" -pthread -lz
mkdir -p "$(dirname "$out")"
"$view" shot "$mesh" "$@" -o "$out"
