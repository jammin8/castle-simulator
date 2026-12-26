#!/bin/zsh
set -e
root=${0:A:h:h}
[ -n "$1" ] || { echo "usage: Tools/join32.sh <new folder>   tries every patch of build 32 on a copy; never touches Sources"; exit 64; }
mkdir "$1" || exit 1
cd "$1" || exit 1
mkdir Sources Build
cp $root/Sources/*.swift Sources/
[ -n "$OVER" ] && cp ${~OVER}/*.swift Sources/
cp $root/Build/Parts.txt Build/
bad=0
for p in flame-Encampment lens-Sky-moon flame-Sky sky-low rain-haze flame-Understory flame-GiantView flame-FlyerView flame-HeroView flame-Warmup flame-MachineView flame-FireView ${=EXTRA}; do
  f=$root/Build/Patches/$p.patch
  if [ ! -f $f ]; then echo "missing $p"; bad=1; continue; fi
  if patch -N -s -p1 --dry-run < $f >/dev/null 2>&1; then patch -N -s -p1 < $f; echo "ok      $p"
  elif patch -R -s -f -p1 --dry-run < $f >/dev/null 2>&1; then echo "in      $p"
  else echo "FAILS   $p"; bad=1; fi
done
grep -q '^Flame ' Build/Parts.txt || echo 'Flame FlameField MoonRead' >> Build/Parts.txt
find . -name '*.orig' -delete
exit $bad
