#!/bin/bash
PATH=$HOME/.local/bin:$PATH
n=$1; part=$2; O=Build/Form/try/fly; W=tmp-fly/$n-$part; mkdir -p $O $W; export FORM_THREADS=2
g++ -std=c++20 -O2 -o $W/fly Tools/Form/treefly.cpp -lpthread || exit 1
all() { while read -r k a; do $1 $k $a & done <<T
oak oak 12 13 7.6 1.0 2.4
spruce spruce 4 24 5.3 0.72 2.6
pine pine 3 15 6.4 0.66 4.4
birch birch 6 11 3.0 0.23 24
T
wait; }
measure() { k=$1; shift; $W/fly "$@" $O/$n-$k.csv measure > $W/$k.txt; }
film() { k=$1; shift; $W/fly "$@" $W/$k film > /dev/null; }
all $part
if [ $part = measure ]; then cat $W/*.txt; exit; fi
ffmpeg -loglevel error -y -framerate 24 -i $W/oak-%03d.ppm -framerate 24 -i $W/spruce-%03d.ppm -framerate 24 -i $W/pine-%03d.ppm -framerate 24 -i $W/birch-%03d.ppm -filter_complex "[0][1]hstack[a];[2][3]hstack[b];[a][b]vstack" -c:v libx264 -crf 17 -pix_fmt yuv420p $O/$n-flight.mp4
for i in 003 033 060 087 110; do ffmpeg -loglevel error -y -i $W/oak-$i.ppm -i $W/spruce-$i.ppm -i $W/pine-$i.ppm -i $W/birch-$i.ppm -filter_complex hstack=4 $O/$n-$i.png; done
