#!/bin/bash
set -u
T=$HOME/.t3/scratch/vesper-form
r=$(realpath $1); now=$(realpath $2); shift 2
v=$T/out/view6; bank=${BANK:-$T/fine5}; w=${WHOLE:-$r/world.vmsh}; mkdir -p $r/near
one() {
  q=$1; n=$r/near/$q
  eye=$(nice $v shot $w $q -o $n-without.png --views $r/views.txt --threads 3 --size 1400x880 2>&1 | grep -o "[-0-9.]*,[-0-9.]*,[-0-9.]* >" | head -1 | cut -d' ' -f1)
  [ -n "$eye" ] || { echo "no eye for $q"; return; }
  nice ${NEAR_TOOL:-$T/out/near4} $w $now $bank $n.vmsh $eye ${NEAR_FAR:-26} ${NEAR_CELL:-0.035} ${NEAR_GAIN:-1} | tail -1 | sed "s/^/$q: /"
  cp ${w%.vmsh}.names $n.names
  nice $v shot $n.vmsh $q -o $n.png --views $r/views.txt --threads 3 --size 1400x880 > /dev/null 2>&1
  rm -f $n.vmsh $n.vmsh.tree $n.names
}
k=0
for q in "$@"; do one $q & k=$((k + 1)); [ $((k % 4)) = 0 ] && wait; done
wait
