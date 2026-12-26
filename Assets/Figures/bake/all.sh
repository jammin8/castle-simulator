#!/bin/bash
cd ~/.t3/scratch/vesper-figures; export OMP_NUM_THREADS=1
P="${@:-skins hairs devices cloths}"
printf '%s\n' $P | xargs -P 4 -I{} sh -c 'timeout 170 ./bl.sh -t 1 -P bake/atlas.py -- {} > work/atlas-{}.txt 2>&1'
for p in $P; do grep -v Blender work/atlas-$p.txt | tail -2; done; ./bl.sh -t 2 -P bake/atlasjoin.py | grep -i error
