set -u
mkdir -p out w; rm -f w/*.swift out/*
for m in Siege Site Routes Air Beasts BeastsLink Fire FireLink Masonry MasonryLink Nightfall Weather Muster; do cp $SRC/$m.swift w/; done
cp Tools/qa/never/where.swift w/main.swift
nice swiftc -swift-version 5 -O -wmo w/*.swift -D BEASTS -o w/where > out/build.txt 2>&1 || { grep error: out/build.txt | head -20; exit 1; }
for s in $(seq 1 8); do echo "$s A"; echo "$s D"; done | xargs -P 4 -L 1 sh -c 'nice timeout 1500 w/where $0 $1 > out/$1-$0.jsonl 2> out/$1-$0.err'
wc -l out/*.jsonl | tail -1
