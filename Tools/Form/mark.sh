#!/bin/bash
set -u
r=$(cd "$1" && pwd) || exit 1
s=${SITE_AT:-$HOME/.t3/scratch/vesper-reach/Build/Join34}
make=${SITE_MAKE:-$s/in/site/make}
py=${FORM_PY:-$HOME/.t3/scratch/vesper-form/venv/bin/python}
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
mkdir $d/make $d/out; cp $make/* $d/make/
if [ -n "${SITE_READY:-}" ]; then cp $SITE_READY/{Site,SiteGround,Routes}.swift $d/out/ || exit 1
else (cd $d/make && gcc -O2 -o floors floors.c -lm && gcc -O2 -o route route.c -lm && OLD= nice $py site.py $r $d/out) > $r/site.log 2>&1 || { grep STOP $r/site.log; echo "STOP: Site was not made, see $r/site.log"; exit 1; }; [ -s $d/out/Site.swift ] && ! grep -q "^STOP" $r/site.log || { grep STOP $r/site.log; echo "STOP: the generator refused this round"; exit 1; }; fi
echo 'print(String(Site.mark, radix: 16))' > $d/out/main.swift
swiftc -Onone -o $d/mark $d/out/*.swift $(for f in ${SITE_NEEDS:-}; do echo $s/Sources/$f; done) > $d/swift.log 2>&1 || { grep error: $d/swift.log | sort | uniq -c | head -20; echo "STOP: Site does not compile"; exit 1; }
m=$($d/mark) || exit 1
[ -z "${SITE_READY:-}" ] && mkdir -p $r/site && cp $d/out/{Site,SiteGround,Routes}.swift $r/site/
echo $m > $r/site.txt; echo "mark $m"
