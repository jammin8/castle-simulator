#!/bin/zsh
set -eu
from="$1"; out="$2"; shift 2
encoder="$(xcode-select -p)/usr/bin/TextureConverter"
one() {
  local name=${1:t:r} block=$2 extra=(--gamma_in=1.0 --gamma_out=1.0)
  [[ $name = *color ]] && extra=(--gamma_in=sRGB --gamma_out=sRGB --srgb_format)
  "$encoder" --compression_format=ASTC$block --compressor=ARM --compression_quality=Normal --wrap_mode=Repeat --channel_weighting=Linear $extra --alpha_mode=Preserve --output="$out/$name.ktx" "$1" > /tmp/vesper-encode-$name.log 2>&1 || { cat /tmp/vesper-encode-$name.log; return 1; }
}
n=0
for f in "$@"; do
  block=6x6
  [[ $f = *shape ]] && block=5x5
  one "$from/$f.png" $block &
  (( ++n % 2 )) || wait
done
wait
