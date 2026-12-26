#!/bin/zsh
set -u
cd "${0:A:h:h}"
usage() { echo "usage: Tools/radiance.sh check | court | world [--quick] | shots court|world | time court|world"; exit 64; }
[ $# -ge 1 ] || usage
verb=$1; kind=${2:-court}
out=Build/Radiance

build() {
  local kind=$1 work n f
  local files=(Radiance Site Sky) flags=()
  if [ $kind = world ]; then
    flags=(-D WORLD)
    files+=(${=RADIANCE_FILES:-Citadel Valley ValleyData Highlands Bedrock Beacons Scans Air Rocks Forest Outworks})
  fi
  mkdir -p $out/$kind
  work=$(mktemp -d $out/src.XXXXXX)
  for n in $files; do [ -f Sources/$n.swift ] && cp Sources/$n.swift $work/; done
  cp Tests/radiance.swift $work/bench.swift
  Tools/compile.sh xcrun swiftc -swift-version 5 -O -wmo -parse-as-library $flags -target arm64-apple-macosx15.0 $work/*.swift -o $work/bench > $out/$kind/log 2>&1
  local code=$?
  if [ $code = 0 ]; then mv $work/bench $out/$kind/bench; else grep 'error:' $out/$kind/log | sort -u | head -20; fi
  rm -rf $work
  return $code
}

bake() {
  local kind=$1 rays=$2 judged=$3 dir=$out/$1
  rm -f $dir/scene.bin
  Tools/render.sh picture $dir/bench export $kind $dir || return 1
  Tools/dell.sh radiance-$kind "rm -rf out && mkdir out && g++ -std=c++20 -O3 -ffast-math -march=native -o bake Assets/Radiance/bake.cpp -lpthread && ./bake check && ./bake $dir/scene.bin $rays $judged" Assets/Radiance/bake.cpp $dir/scene.bin || return 1
  cp Build/Dell/radiance-$kind/{vesper.rad,points.bin} $dir/ || return 1
  for f in Build/Dell/radiance-$kind/*.bmp; do sips -s format png $f --out $dir/${f:t:r}.png > /dev/null && rm $f; done
  Tools/render.sh picture $dir/bench match $kind $dir || return 1
  if [ $kind = world ]; then cp $dir/vesper.rad Assets/Radiance/vesper.rad && ls -la Assets/Radiance/vesper.rad; fi
}

case $verb in
  check) Tools/dell.sh radiance-check 'g++ -std=c++20 -O3 -ffast-math -march=native -o bake Assets/Radiance/bake.cpp -lpthread && ./bake check' Assets/Radiance/bake.cpp ;;
  build) build $kind ;;
  court) build court && bake court 512 384 ;;
  world) build world || exit 1; if [ "${2:-}" = --quick ]; then bake world 128 64; else bake world 768 192; fi ;;
  shots) Tools/render.sh picture $out/$kind/bench shots $kind $out/$kind ;;
  time) Tools/render.sh time $out/$kind/bench time $kind $out/$kind ;;
  *) usage ;;
esac
