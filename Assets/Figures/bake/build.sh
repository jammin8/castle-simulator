#!/bin/bash
cd ~/.t3/scratch/vesper-figures; export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1
printf '%s\n' "${@:-heads:orcs heads:goblins heads:clans heads:men heads:elves heads:dwarves torso arms rest racks}" | tr ' ' '\n' | awk 'NF && !x[$0]++' | xargs -P 4 -I{} sh -c 'timeout 1500 ./bl.sh -t 1 -P bake/outfit.py -- {} > work/log-$(echo {} | tr ":," "--").txt 2>&1'
for f in work/log-*.txt; do echo "== $f"; grep -v "^Blender" $f | tail -${L:-4}; done
