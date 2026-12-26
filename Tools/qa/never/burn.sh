set -u
mkdir -p out one
for m in Siege Site Routes Air Beasts BeastsLink Fire FireLink Masonry MasonryLink Nightfall Weather Muster; do cp Build/Keep/src-32f/$m.swift one/; done
cp Tools/qa/never/main.swift one/
nice swiftc -swift-version 5 -O -wmo one/*.swift -D BEASTS -o one/never > out/build.txt 2>&1; echo "built $?"
seq 1 4 | xargs -P 4 -I N sh -c 'nice timeout 600 one/never N N 1 A burn > out/burn-N.json 2> out/burn-N.err'
grep -h -m1 "Fatal" out/*.err; echo done
