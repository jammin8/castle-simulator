#!/bin/zsh
set -u
cd "${0:A:h:h}" || exit 1
fail() { print "NOT SET: $1"; exit 1; }
[ $# = 1 ] || { print "usage: Tools/seen.sh <trial, for example 33o>   (the trial has been looked at and is good: it becomes the base of every build and check)"; exit 64; }
n=${1#src-}; src=Build/Keep/src-$n game=Build/Keep/vesper-$n trial=Build/Trial-$n
[[ "$n" == [0-9]*([a-z0-9]) ]] || fail "$n is no trial name"
for f in main PartCatalog ScenePart; do [ -s $src/$f.swift ] || fail "$src/$f.swift is missing"; done
[ -x $game ] || fail "$game is missing"
[ -e $trial/vesper.failed ] && fail "trial $n failed ($trial/vesper.failed)"
if [ -f $trial/vesper.files ]; then
  cmp -s $game $trial/vesper || fail "$game is not the program in $trial"
  odd=$(diff <(awk '{print $1, $2}' $trial/vesper.files | sort) <(cd $src && for f in *.swift; do print "$(md5 -q $f) $f"; done | sort) | head -5)
  [ -z "$odd" ] || fail "$src is not what $game was built from:
$odd"
else
  print "$trial/vesper.files is missing, so nothing proves that $game was built from $src"
fi
names=$(grep -oE '\("[A-Za-z0-9_]+"' $src/PartCatalog.swift | tr -d '("' | sort)
for p in "${PARTS:-}" Build/Keep/parts-$n.txt /tmp/join$n/Build/Parts.txt Build/Parts.txt; do
  [ -n "$p" ] && [ -f "$p" ] || continue
  [ "$(grep -v '^#' "$p" | awk 'NF {print $1}' | sort)" = "$names" ] || continue
  [ "$p" = Build/Keep/parts-$n.txt ] || { cp "$p" Build/Keep/.parts.$$ && mv Build/Keep/.parts.$$ Build/Keep/parts-$n.txt; }
  break
done
[ -f Build/Keep/parts-$n.txt ] || print "no Parts.txt fits the parts of $n; give it as PARTS=<file>. Parts are taken from the catalog alone"
was=$(readlink Build/Keep/current 2>/dev/null)
mkdir -p Build/Good || exit 1
for f in $src/*.swift; do
  [[ ${f:t:r} == (main|Field|PartCatalog) ]] && continue
  cmp -s $f Build/Good/${f:t} || { cp -p $f Build/Good/.${f:t}.$$ && mv Build/Good/.${f:t}.$$ Build/Good/${f:t}; } || fail "Build/Good/${f:t} could not be written"
done
print $n > Build/Keep/.latest.$$ && mv Build/Keep/.latest.$$ Build/Keep/latest.txt
ln -s src-$n Build/Keep/.current.$$ && mv -fh Build/Keep/.current.$$ Build/Keep/current || fail "the link could not be set"
print "base is now trial $n${was:+ (was ${was#src-})}: Build/Keep/current, Build/Good, latest.txt. Sources is unchanged"
slips=(Build/Ready/*/slip(N)); (( $#slips )) && print "$#slips slips are waiting: Tools/ready.sh --all"
exit 0
