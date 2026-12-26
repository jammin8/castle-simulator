#!/bin/zsh
set -eu
root="${0:A:h:h}"
cd "$root"
work="${SCANS_WORK:-/tmp/vesper-scans-source}"
out=Assets/Scans
build=Build/Scans
agent="texture-fetch/1.0"
encoder="$(xcode-select -p)/usr/bin/TextureConverter"
list=(
  "castle haven castle_wall_slates 4k 4096 2.5 0.235,0.222,0.200 0.60 0.55 6x6 6x6"
  "ashlar haven medieval_blocks_03 2k 2048 2.0 0.255,0.240,0.215 0.65 0.50 5x5 6x6"
  "cliff ambient Rock051 2K-JPG 2048 4.0 0.165,0.160,0.152 0.55 0.60 5x5 6x6"
  "slate haven grey_roof_tiles_02 2k 2048 1.5 0.095,0.100,0.108 0.70 0.50 5x5 6x6"
  "mud haven brown_mud_03 4k 2048 1.3 0.078,0.062,0.046 0.90 0.70 5x5 6x6"
  "dirt haven playground_sand 2k 2048 2.07 0.120,0.096,0.071 0.60 0.60 5x5 6x6"
  "gravel haven gravel_stones 2k 2048 2.0 0.150,0.144,0.135 0.90 0.60 5x5 6x6"
  "grass haven forrest_ground_01 2k 2048 2.0 0.072,0.078,0.036 0.70 0.70 5x5 6x6"
  "moss haven mossy_rock 2k 2048 3.0 0.112,0.116,0.078 0.60 0.60 5x5 6x6"
  "oak haven weathered_planks 2k 2048 2.0 0.115,0.090,0.068 0.75 0.40 5x5 6x6"
  "steel haven rusty_metal_04 2k 2048 2.0 0.270,0.248,0.222 0.70 0.60 5x5 6x6"
  "mail ambient Chainmail002 1K-JPG 1024 0.35 0.380,0.375,0.365 0.80 0.40 5x5 6x6"
  "leather haven brown_leather 2k 1024 0.4 0.075,0.050,0.034 0.80 0.60 5x5 6x6"
  "cloth haven rough_linen 2k 1024 0.27 0.420,0.420,0.420 0.00 0.70 5x5 6x6"
  "bark haven pine_bark 2k 2048 2.0 0.098,0.080,0.064 0.60 0.60 5x5 6x6"
  "snow haven snow_02 2k 2048 2.0 0.720,0.745,0.780 0.50 0.80 5x5 6x6"
  "flagstone haven monastery_stone_floor 2k 2048 1.8 0.175,0.162,0.148 0.45 0.50 5x5 6x6"
  "thatch haven riet_01 2k 2048 2.5 0.128,0.108,0.081 0.75 0.50 6x6 6x6"
  "scree haven gray_rocks 2k 2048 1.8 0.150,0.145,0.137 0.60 0.50 5x5 6x6"
  "soil haven farm_soil 2k 2048 2.0 0.058,0.043,0.031 0.80 0.60 5x5 6x6"
  "turf haven sparse_grass 2k 2048 2.0 0.066,0.076,0.034 0.75 0.70 5x5 6x6"
  "timber haven raw_plank_wall 2k 2048 1.87 0.290,0.212,0.138 0.75 0.40 5x5 6x6"
  "beam haven rough_wood 2k 1024 0.5 0.135,0.116,0.096 0.80 0.50 5x5 6x6"
  "wool haven poly_wool_herringbone 2k 1024 0.27 0.400,0.400,0.400 0.00 0.70 5x5 6x6"
  "hide haven fabric_leather_02 2k 1024 0.5 0.125,0.084,0.055 0.75 0.60 5x5 6x6"
  "leaf ambient LeafSet024 2K-JPG 1024 0.3 0.060,0.098,0.030 0.80 0.00 5x5 6x6"
)
pull() { curl -sSfL --retry 3 -A "$agent" -o "$2" "$1" || { echo "failed $1"; exit 1; } }
fetch() {
  local name=$1 kind=$2 id=$3 res=$4 dir="$work/$1"
  [ -f "$dir/done" ] && return 0
  mkdir -p "$dir"
  if [ $kind = haven ]; then
    pull "https://polyhaven.com/a/$id" "$dir/page.html"
    grep -q 'publicdomain/zero/1.0' "$dir/page.html" && grep -q 'CC0' "$dir/page.html" || { echo "$name: licence not confirmed"; return 1; }
    local base="https://dl.polyhaven.org/file/ph-assets/Textures"
    local tone=diff
    [ $id = brown_leather ] && tone=albedo
    pull "$base/jpg/$res/$id/${id}_${tone}_$res.jpg" "$dir/color.jpg"
    pull "$base/png/$res/$id/${id}_nor_gl_$res.png" "$dir/normal.png"
    pull "$base/jpg/$res/$id/${id}_rough_$res.jpg" "$dir/rough.jpg"
    pull "$base/jpg/$res/$id/${id}_ao_$res.jpg" "$dir/occlusion.jpg"
    pull "$base/png/$res/$id/${id}_disp_$res.png" "$dir/height.png"
  else
    pull "https://ambientcg.com/a/$id" "$dir/page.html"
    grep -qi 'CC0' "$dir/page.html" || { echo "$name: licence not confirmed"; return 1; }
    pull "https://ambientcg.com/get?file=${id}_$res.zip" "$dir/pack.zip"
    local pair
    for pair in Color:color NormalGL:normal Roughness:rough AmbientOcclusion:occlusion Displacement:height Metalness:metal Opacity:opacity; do
      unzip -p "$dir/pack.zip" "${id}_${res}_${pair%%:*}.jpg" > "$dir/${pair##*:}.jpg" 2>/dev/null || rm -f "$dir/${pair##*:}.jpg"
    done
  fi
  touch "$dir/done"
  echo "$name fetched"
}
case "${1:-}" in
  fetch)
    jobs=()
    for row in $list; do
      f=(${=row})
      fetch $f[1] $f[2] $f[3] $f[4] &
      jobs+=($!)
    done
    bad=0
    for j in $jobs; do wait $j || bad=1; done
    exit $bad ;;
  process)
    mkdir -p $out
    [ -x $build/pack ] || { echo "run Tools/scans.sh build first"; exit 1; }
    one() {
      local f=(${=1})
      $build/pack "$work/$f[1]" "$work/$f[1]/ready" $f[5] $f[7] $f[8] $f[9] $f[1]
      local side extra block
      for side in albedo normal packed; do
        extra=(--gamma_in=1.0 --gamma_out=1.0); block=$f[11]
        [ $side = albedo ] && extra=(--gamma_in=sRGB --gamma_out=sRGB --srgb_format)
        [ $side = normal ] && block=$f[10]
        [ $side = packed ] && extra+=(--alpha_mode=Preserve)
        "$encoder" --compression_format=ASTC$block --compressor=ARM --compression_quality=Normal --wrap_mode=Repeat --channel_weighting=Linear $extra --output="$out/$f[1]-$side.ktx" "$work/$f[1]/ready/$side.png" > "$work/$f[1]/$side.log" 2>&1 || { cat "$work/$f[1]/$side.log"; return 1; }
      done
    }
    only="${2:-}"
    n=0
    for row in $list; do
      f=(${=row})
      [ -z "$only" ] || [[ ",$only," == *",$f[1],"* ]] || continue
      one "$row" &
      (( ++n % 3 )) || wait
    done
    wait
    du -sh $out ;;
  build)
    mkdir -p $build
    flags=(-swift-version 5 -O -wmo -parse-as-library -suppress-warnings -target arm64-apple-macosx15.0)
    swiftc $flags -DSCANS_PACK Tests/scans.swift -o $build/pack &
    one=$!
    swiftc $flags Sources/Scans.swift Sources/Sky.swift Tests/scans.swift -o $build/scans &
    two=$!
    wait $one && wait $two ;;
  test)
    $build/scans check
    $build/scans library $build/library ;;
  *) echo "usage: Tools/scans.sh fetch | build | process [names] | test"; exit 64 ;;
esac
