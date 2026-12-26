set -u
mkdir -p out four
rm -f four/*.swift out/*.json out/*.err
for m in Siege Site Routes Air Beasts BeastsLink Fire FireLink Masonry MasonryLink Nightfall Weather Muster; do cp Build/Keep/src-32f/$m.swift four/; done
sed -i 's/modules: \[masonry, fire, beasts\]/modules: [masonry, fire]/' four/Muster.swift
grep -q 'modules: \[masonry, fire\])' four/Muster.swift || { echo "the creatures could not be taken out"; exit 1; }
cp Tools/qa/never/main.swift four/
sha1sum four/*.swift > out/files.txt
nice swiftc -swift-version 5 -O -wmo four/*.swift -D BEASTS -o four/never > out/build.txt 2>&1; code=$?; echo "built $code"
[ $code = 0 ] || { grep "error:" out/build.txt | head -20; exit 1; }
seq 1 24 | xargs -P 4 -I N sh -c 'nice timeout 1500 four/never N N 1 A full > out/four-full-N.json 2> out/four-full-N.err'
echo done
