set -u
mkdir -p out three
rm -f three/*.swift out/*.json out/*.err
cp Build/QA/never/p25/*.swift three/
cp Build/Keep/src-32f/Masonry.swift Build/Keep/src-32f/MasonryLink.swift three/
cp Tools/qa/never/main.swift three/
sha1sum three/*.swift > out/files.txt
nice swiftc -swift-version 5 -O -wmo three/*.swift -o three/never > out/build.txt 2>&1; code=$?; echo "built $code"
[ $code = 0 ] || { grep "error:" out/build.txt | head -20; exit 1; }
seq 1 24 | xargs -P 4 -I N sh -c 'nice timeout 1500 three/never N N 1 A full > out/three-full-N.json 2> out/three-full-N.err'
echo done
