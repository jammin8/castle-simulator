set -u
mkdir -p out five
rm -f five/*.swift out/*.json out/*.err
cp Build/QA/never/p25/*.swift five/
cp Build/QA/never/oldram/Siege.swift five/
cp Tools/qa/never/main.swift five/
sha1sum five/*.swift > out/files.txt
nice swiftc -swift-version 5 -O -wmo five/*.swift -o five/never > out/build.txt 2>&1; code=$?; echo "built $code"
[ $code = 0 ] || { grep "error:" out/build.txt | head -20; exit 1; }
seq 1 24 | xargs -P 4 -I N sh -c 'nice timeout 1500 five/never N N 1 A full > out/five-full-N.json 2> out/five-full-N.err'
echo done
