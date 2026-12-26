#!/bin/zsh
set -u
root="${0:A:h:h:h}"
cd "$root"
[ $# -ge 1 ] || { echo "usage: Tools/qa/build-sanitized.sh <build number> [thread|address] [--new]"; exit 64; }
n=$1 kind=${2:-thread}
[[ $kind == --* ]] && kind=plain
home=Build/QA/$n
if [ ! -d $home/src ] || [[ " $* " == *" --new "* ]]; then
  mkdir -p $home; rm -rf $home/src
  cp -Rp Build/Integration/src Build/Integration/vesper $home/
fi
out=$home/$kind
mkdir -p $out
rm -rf $out/kit; cp -R Tools/qa/probe $out/kit
extra=()
case $kind in
  thread) extra=(-sanitize=thread -g) ;;
  address) extra=(-sanitize=address -g) ;;
esac
define=()
grep -q "crowd.update" $home/src/main.swift && define=(-D CROWD)
grep -q "Sight.shared.veil" $home/src/main.swift && define+=(-D FOG)
grep -q "DirectorPart.live" $home/src/main.swift && define+=(-D FILM)
grep -q "lazy var pace" $home/src/main.swift && define+=(-D PACE)
grep -q "floor: field.cameraFloor" $home/src/main.swift && define+=(-D FLOOR)
common=(-swift-version 5 -O -target arm64-apple-macosx15.0 $extra)
probe=(xcrun swiftc $common -module-name qa $define -I $out $out/kit/*.swift $out/libvesper.a -o $out/qa)
if [ ! -f $out/libvesper.a ] || [ $home/src/main.swift -nt $out/libvesper.a ] || [[ " $* " == *" --new "* ]]; then
  rm -rf $out/core; mkdir -p $out/core
  cp $home/src/*.swift $out/core/
  sed '/^let app = NSApplication.shared/,$d' $home/src/main.swift > $out/core/Game.swift
  rm -f $out/core/main.swift
  core=(xcrun swiftc $common -wmo -num-threads 2 -enable-testing -parse-as-library -D SOUNDSCAPE_TEST -module-name vesper
    -emit-library -static -emit-module -emit-module-path $out/vesper.swiftmodule $out/core/*.swift -o $out/libvesper.a)
else
  core=(true)
fi
{ echo '#!/bin/zsh'; echo "${(@q)core} > $out/core.log 2>&1 || { rm -f $out/libvesper.a; exit 2; }"; echo "${(@q)probe} > $out/probe.log 2>&1 || exit 3"; } > $out/both.sh
Tools/compile.sh zsh $out/both.sh
code=$?
echo "build $n $kind exit $code"
[ $code = 2 ] && grep 'error:' $out/core.log | sort -u | head -20
[ $code = 3 ] && grep 'error:' $out/probe.log | sort -u | head -40
exit $code
