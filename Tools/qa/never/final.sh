set -u
mkdir -p out one two
for m in Siege Site Routes Air Beasts BeastsLink Fire FireLink Masonry MasonryLink Nightfall Weather Muster; do cp Build/Keep/src-33c/$m.swift one/; done
rm -f two/*.swift; cp one/*.swift two/; sed -i 's/modules: \[masonry, fire, beasts\]/modules: [masonry, fire]/' two/Muster.swift; grep -q 'modules: \[masonry, fire\]' two/Muster.swift || { echo 'creatures could not be taken out'; exit 1; }
cp Tools/qa/never/main.swift one/; cp Tools/qa/never/main.swift two/
build() { nice swiftc -swift-version 5 -O -wmo $1/*.swift $2 -o $1/never > out/build-$1.txt 2>&1; echo "$1 $?" >> out/built.txt; }
rm -f out/built.txt; build one "-D BEASTS" & build two "-D BEASTS" & wait
sha1sum one/*.swift > out/files.txt; cat out/built.txt; grep -h "error:" out/build-*.txt | head
rm -f out/*.json
{ for s in 1 2; do echo "one $s burn"; echo "two $s burn"; done; for s in $(seq 1 24); do echo "one $s full"; done; for s in $(seq 1 24); do echo "two $s full"; done; } | xargs -P 4 -L 1 sh -c '[ -x $0/never ] && nice timeout 1500 $0/never $1 $1 1 A $2 > out/$0-$2-$1.json 2> out/$0-$2-$1.err'
echo done
