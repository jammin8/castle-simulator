#!/bin/zsh
set -u
cd "${0:A:h:h}"
out=Build/Review
mkdir -p $out Build/Evidence/review
if [ "${1:-}" != "--rerun" ]; then
  work=$(mktemp -d $out/src.XXXXXX)
  trap 'rm -rf "$work"' EXIT
  names=($(sed -nE 's/^for f in (.*) "\$@"; do cp.*/\1/p' Tools/integrate.sh) Bedrock Lens Director)
  for n in ${names:#(main|HUD)}; do [ -f Sources/$n.swift ] && cp Sources/$n.swift $work/; done
  cp Tools/Review.swift $work/
  code=1
  for try in 1 2 3 4 5; do
    Tools/compile.sh xcrun swiftc -swift-version 5 -O -wmo -parse-as-library -target arm64-apple-macosx15.0 $work/*.swift -o $work/review > $out/log 2>&1
    code=$?
    [ $code = 0 ] && break
    swapped=0
    for f in $(grep -oE '[A-Za-z]+\.swift:[0-9]+:[0-9]+: error' $out/log | cut -d. -f1 | sort -u); do
      if [ -f Build/Good/$f.swift ] && ! cmp -s Build/Good/$f.swift $work/$f.swift; then
        cp Build/Good/$f.swift $work/; swapped=1; echo "using last good $f"
      fi
    done
    [ $swapped = 1 ] || break
  done
  if [ $code != 0 ]; then grep 'error:' $out/log | grep -v '`-' | sort -u | head -20; exit $code; fi
  mv $work/review $out/review
  [ "${1:-}" = "--build" ] && exit 0
else
  shift
fi
kind=picture
case " $* " in *" --bench "*|*" --range "*|*" --film "*) kind=time ;; esac
Tools/render.sh $kind $out/review "$@"
