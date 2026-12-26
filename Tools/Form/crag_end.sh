set -u
root=$HOME/.t3/scratch/vesper-form; mkdir -p Build/Form/tmp Build/Form/try; t=Build/Form/try; w=Build/Form/tmp
[ Build/Form/look -nt Tools/Form/crag_look.cpp ] || g++ -std=c++20 -O3 -march=native -w -fno-math-errno -pthread Tools/Form/crag_look.cpp -o Build/Form/look
five=$root/${GROUND:-nine}; export CRAG_PLANS=$five CRAG_NOW=$five/now CRAG_LAND=${CRAG_LAND:-$root/land}
far() { box=$1; h=0.075; slack=${FAR_SLACK:-1.6}; look=$1; grain=0.5; view=crag_far.txt; case $1 in -*) frame=-200,-90,-230,90;; *) frame=80,250,-230,90;; esac; export CRAG_SCALE=4 CRAG_BUSY=$five/rock/crag-keep.u8; IFS=, read a b c d <<< "$1"; scan=$a,0,$c,$b,120,$d; }
site() { unset CRAG_SCALE CRAG_BUSY grain; thrift=1; cut=; case $1 in
 south) thrift=0.6; box=-93,96,-16,42; h=0.065; slack=1.2; look=-66,70,-20,60; view=crag_south.txt; scan=-40,0,-6,48,20,42;;
 east) box=0,96,-89,-16; thrift=0.7; h=0.07; slack=1.05; look=30,120,-100,-4; view=crag_east.txt; scan=44,-6,-89,90,30,-16;;
 west) box=-93,0,-89,-16; thrift=0.7; h=0.07; slack=1.05; look=-112,-30,-100,-4; view=crag_west.txt; scan=-80,-6,-89,-44,30,-16;;
 north) box=-93,96,-141,-89; thrift=1.0; h=0.07; slack=1.05; look=-112,120,-150,-80; view=crag_north.txt; scan=-60,0,-126,70,30,-96;;
 patch) thrift=0.35; box=-15,13,1,16; h=0.065; slack=1.2; look=-34,34,-14,42; view=crag_patch.txt; scan=-15,0,1,13,14,16;;
 far-1) far 80,250,-80,0;;
 far-2) far 80,250,0,90;;
 far-3) far 80,250,-155,-80;;
 far-4) far 80,250,-230,-155;;
 far-5) far -200,-90,-230,-70;;
 far-6) far -200,-90,-70,90;;
 quarrel) box=38,57,41,60; h=0.065; slack=1.2; cut=; look=30,66,34,68; view=crag_quarrel.txt; scan=38,-6,41,57,6,60;;
 whale) box=-42,-8,-167,-126; h=0.075; slack=1.25; cut=; look=-60,10,-180,-112; view=crag_whale.txt; scan=-42,0,-167,-8,40,-126;;
 small) box=44,74,-94,-64; h=0.06; slack=1.2; cut=; look=38,100,-102,-50; view=crag_small.txt; scan=44,0,-94,74,24,-64;;
esac; }
build() { site $1; case $1 in south|east|west|north|patch) frame=;; far-*) ;; *) frame=$box;; esac; CRAG_FRAME=$frame CRAG_HOLE=$cut /usr/bin/time -f "%M KB most, %e s" python Tools/Form/crag_build.py crag-$1 $box ${FINE_ROCK:-$h} ${SLACK:-$slack} $thrift && python Tools/Form/crag_edge.py $t/crag-$1 Build/Form/look $five/now; }
bounds() { case $1 in south) echo "-93 96 -16 42";; west) echo "-93 0 -89 -16";; north) echo "-93 96 -141 -89";; east) echo "0 96 -89 -16";; esac; }
finish() { d=Build/Form/tmp/finish; mkdir -p $d/raw; sides="south west north east"; [ $d/thin -nt Tools/Form/crag_thin.cpp -a $d/thin -nt Tools/Form/crag_cross.hpp ] || g++ -std=c++20 -O3 -march=native -w -fno-math-errno -pthread Tools/Form/crag_thin.cpp -o $d/thin; [ $d/cross -nt Tools/Form/crag_cross.hpp ] || g++ -std=c++20 -O3 -march=native -w -fno-math-errno -pthread Tools/Form/crag_cross.cpp -o $d/cross; python Tools/Form/crag_near.py $five $d/way.f32 || return 1; export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 FORM_THREADS=1
 for q in $sides; do { $d/thin $t/crag-$q.vmsh $d/raw/crag-$q.vmsh $t/crag-$q-keep.u8 $d/way.f32 ${THIN:-0.032} $(bounds $q) && if [ $q = east ]; then python Tools/Form/crag_mend.py $d/raw/crag-$q.vmsh $d/raw/crag-$q.vmsh $five/now $t/crag.txt; fi; } & done; wait
 python Tools/Form/crag_tidy.py find $d/loose.json $d/raw/crag-{south,west,north,east}.vmsh || return 1
 for q in $sides; do { for e in -cut.vmsh -chips.vmsh -keep.u8 -rim.f32 -work.txt; do cp -f $t/crag-$q$e $d/crag-$q$e; done; python Tools/Form/crag_tidy.py $d/raw/crag-$q.vmsh $d/crag-$q.vmsh $five/now $d/crag-$q-keep.u8 $d/loose.json; python Tools/Form/crag_edge.py $d/crag-$q x $five/now; } > $d/$q.log 2>&1 & done; wait; cat $d/{south,west,north,east}.log
 python -I Tools/Form/crag_sift.py $d $d/way.f32 ${MOST:-1192000} $d
 for q in $sides; do { b=$(bounds $q); python -W ignore Tools/Form/crag_blocks.py $d/crag-$q.vmsh $d/crag-$q-keep.u8 $d/blocks-$q.vmsh ${b// /,} ${REACH:-4.5} $t/crag.txt $five/now > $d/blocks-$q.log 2>&1 && mv $d/blocks-$q.vmsh $d/crag-$q.vmsh; } & done; wait; tail -n 2 $d/blocks-{south,west,north,east}.log
 for q in south west north east; do python -W ignore Tools/Form/crag_ways.py $d/crag-$q.vmsh $t/crag.txt $d/crag-$q-keep.u8 $d/ways-$q.vmsh $five/now > $d/ways-$q.log 2>&1 & done; wait; cat $d/ways-{south,west,north,east}.log; for q in south west north east; do [ -s $d/ways-$q.vmsh ] && mv $d/ways-$q.vmsh $d/crag-$q.vmsh; done; python Tools/Form/crag_slot.py $d/crag-east.vmsh $five/now $d/slot-east.vmsh $d/chimney.json; [ -s $d/slot-east.vmsh ] && mv $d/slot-east.vmsh $d/crag-east.vmsh
 for q in $sides; do { for g in 1 2; do python Tools/Form/crag_foot.py $d/crag-$q.vmsh $five/now $(bounds $q) $d/crag-$q-keep.u8 $d/low-$q.json > /dev/null; python Tools/Form/crag_last.py $d/crag-$q.vmsh $d/low-$q.json $t/crag.txt $d/last-$q.vmsh > $d/last-$q.log 2>&1 && mv $d/last-$q.vmsh $d/crag-$q.vmsh; done; } & done; wait; tail -n 5 $d/last-{south,west,north,east}.log
 python -c "import numpy as np, os; np.minimum.reduce([np.fromfile('$d/crag-%s-keep.u8' % q, 'u1') for q in ('south', 'east', 'west', 'north')]).tofile('$d/keep-all.u8')"
 for q in $sides; do { b=$(bounds $q); f=$d/crag-$q.vmsh; for p in $sides; do [ $p = $q ] || f="$f $d/crag-$p.vmsh"; done; python -W ignore Tools/Form/crag_seal.py $five/now $d/keep-all.u8 $t/crag.txt ${b// /,} $d/seal-$q.vmsh $d/holes-$q.json $f > $d/seal-$q.log 2>&1; } & done; wait; for q in $sides; do [ -s $d/seal-$q.vmsh ] && mv $d/seal-$q.vmsh $d/crag-$q.vmsh; done; cat $d/seal-{south,west,north,east}.log
 for q in $sides; do python Tools/Form/crag_rest.py $d/crag-$q.vmsh $t/crag-$q-chips.vmsh $d/crag-$q-chips.vmsh & done; wait; python -I Tools/Form/crag_sift.py $d $d/way.f32 ${WHOLE:-1335000} $d
 $d/cross $d/crag-{south,west,north,east}.vmsh
 for q in $sides; do python Tools/Form/crag_foot.py $d/crag-$q.vmsh $five/now $(bounds $q) $d/crag-$q-keep.u8 & done; wait
 for q in $sides; do { b=$(bounds $q); f=$d/crag-$q.vmsh; for p in $sides; do [ $p = $q ] || f="$f $d/crag-$p.vmsh"; done; python -W ignore Tools/Form/crag_seal.py $five/now $d/keep-all.u8 $t/crag.txt ${b// /,} - $d/holes-$q.json $f > $d/holes-$q.log 2>&1; } & done; wait; cat $d/holes-{south,west,north,east}.log
 python Tools/Form/crag_tidy.py find $d/after.json $d/crag-{south,west,north,east}.vmsh; for q in water water-path; do python -I Tools/Form/crag_step.py $d/crag-east.vmsh $t/crag.txt $q; done; 
 python -c "import numpy as np, os; np.minimum.reduce([np.fromfile('$d/crag-%s-keep.u8' % q, 'u1') for q in ('south', 'east', 'west', 'north')]).tofile('$d/keep-all.u8')"; python Tools/Form/crag_through.py $five/now $d/keep-all.u8 $d/through.json $d/crag-{south,west,north,east}.vmsh & python -W ignore Tools/Form/crag_tread.py $five/now $t/crag.txt $d/keep-all.u8 $d/crag-{west,north,east,south}.vmsh; wait; }
give() { from=Build/Form/tmp/finish; share crag-$1; }
share() { for d in $five/rock; do for e in .vmsh -cut.vmsh -chips.vmsh -keep.u8 -rim.f32 -work.txt; do cp ${from:-$t}/$1$e $d/$1$e.new && mv $d/$1$e.new $d/$1$e; done
 python -c "
import os, numpy as np
r = '$d/'; l = [r + n + '-keep.u8' for n in ('crag-south', 'crag-east', 'crag-west', 'crag-north') if os.path.exists(r + n + '-keep.u8')]; np.minimum.reduce([np.fromfile(p, 'u1') for p in l]).tofile(r + 'crag-keep.new'); os.replace(r + 'crag-keep.new', r + 'crag-keep.u8')"; done; echo "SHARED $1"; }
join() { site $1; CRAG=crag-$1 python Tools/Form/world.py crag --near curtain,towers --box=$look --step ${grain:-0.25} --out $w/crag-$1-world || CRAG=crag-$1 python Tools/Form/world.py crag --near curtain --box=$look --step ${grain:-0.25} --out $w/crag-$1-world; }
shots() { site $1; rm -rf $t/crag-$1-shots; mkdir -p $t/crag-$1-shots; FORM_THREADS=4 Build/Form/look $w/crag-$1-world.vmsh Tools/Form/$view $t/crag-$1-shots ${WIDE:-900} ${TALL:-600}
 python -c "
from PIL import Image
import glob
for f in glob.glob('$t/crag-$1-shots/*.png'): Image.open(f).save(f[:-4]+'.jpg', quality=84)"; rm -f $t/crag-$1-shots/*.png; }
measure() { site $1; here=$PWD; (cd $root/scans && OMP_NUM_THREADS=4 OPENBLAS_NUM_THREADS=4 timeout 400 py/bin/python -I scan/cliff.py $here/$w/crag-$1-world.vmsh $here/$t/crag-$1-scan.json box=$scan count=300); }
hold() { site $1; OMP_NUM_THREADS=1 python Tools/Form/crag_hold.py $t/crag-$1.vmsh; }
walk() { python Tools/Form/crag_walk.py $w/crag-east-world.vmsh Build/Form/look $w/ledge.txt $t/crag.txt; }
while [ $# -gt 1 ]; do date; $1 $2 || echo "FAILED $1 $2"; echo "DONE $1 $2"; shift 2; done
