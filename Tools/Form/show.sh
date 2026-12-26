#!/bin/bash
set -u
cd ${FORM_AT:-$HOME/.t3/scratch/vesper-form}
n=$1; shift
r=rounds/round-$n
w=$r/world.vmsh
mkdir -p $r/clay $r/wire
T=$HOME/.t3/scratch/vesper-form
lane="${FORM_LANE:-env VESPER_FIRST=1 $HOME/.t3/scratch/vesper-tools/lane}"
if [ -z "${PART:-}" ]; then
for e in vmsh names places copies ways table; do cp out/world.$e $r/ || exit 1; done
cmp out/world.vmsh $w || exit 1
cp now/made.txt now/inner-depth.u8 now/inner.f32 now/top.f32 now/inner-kind.u8 now/inner-hard.u8 now/middle.f32 now/far.f32 $r/
for f in relief-rock relief-scree relief-turf relief-trod relief-foot relief-scree-up mask-wet mask-cattle; do [ -s now/$f.u8 ] && cp now/$f.u8 $r/; done
for p in tool/parts/*.py tool/plan.py tool/form.cpp tool/press.hpp tool/relief.py tool/crag.hpp; do late=""; [ $p -nt out/world.vmsh ] && late=" CHANGED AFTER THE JOIN"; echo "$p of $(date -r $p '+%Y-%m-%d %H:%M') sha256 $(sha256sum $p | cut -c1-16)$late"; done >> $r/made.txt
cp views.txt $r/
export FORM_CHECK=$HOME/.t3/scratch/vesper-form/out/check FORM_NOW=$PWD/now
FORM_ROOT=$PWD venv/bin/python tool/footcam.py $r foot_front,0,1,${FRONT:-5} foot_ravine,1,2,6 foot_gorge,4,1,8 foot_ditch,3,1,8 wall_foot,0,6,4 2>/dev/null | sed 's/ *#.*//' > $r/feet.txt
[ $(wc -l < $r/feet.txt) = 5 ] && { grep -v "^foot_\|^wall_foot" views.txt > $r/views.txt; cat $r/feet.txt >> $r/views.txt; }
cp water.json $r/; [ -d front ] && mkdir -p $r/front && cp -f front/* $r/front/ && cp now/inner-footing.u8 $r/; venv/bin/python tool/truelines.py now plan.json $r/plan.json || exit 1
venv/bin/python tool/gateline.py $r/plan.json $r/world.places || exit 1
venv/bin/python tool/whole.py $w $r/walk.vmsh decks || exit 1; cp $r/world.places $r/walk.places
for q in ${ONLY:-pictures checks breaks pack}; do PART=$q $lane bash tool/show.sh $n > $r/$q.log 2>&1 & done
wait
ls $r
echo SHOWN
exit
fi
export FORM_CHECK=$T/out/check FORM_NOW=$PWD/now
if [ $PART = checks ]; then
FORM_LAID=$r/plan.json venv/bin/python tool/check.py $r/walk.vmsh $r/joins.md water.json > $r/joins.txt 2>&1 &
nice scans/bin/view check $w --cross --threads 4 > $r/checks.txt 2>&1 &
FORM_ROOT=$PWD nice venv/bin/python tool/wirestats.py $w $r > $r/wirestats.txt 2>&1 &
[ -x $T/out/drape ] && nice $T/venv/bin/python tool/groundcheck.py $w $PWD/now $r > $r/ground.txt 2>&1 &
nice venv/bin/python tool/zones.py $PWD/now $r/plan.json > $r/zones.txt 2>&1 &
nice venv/bin/python tool/rockdist.py $PWD/now/inner.f32 $PWD/now/top.f32 > $r/under.txt 2>&1 &
nice venv/bin/python tool/lived.py $w $T/out/hit > $r/lived.txt 2>&1 &
nice venv/bin/python tool/homes.py $w > $r/homes.txt 2>&1 &
nice venv/bin/python tool/crenels.py ${w%.vmsh} $r/crenels.json > $r/crenels.txt 2>&1 &
nice venv/bin/python tool/windows.py ${w%.vmsh} $r/windows.json > $r/windows.txt 2>&1 &
nice venv/bin/python tool/rooms.py ${w%.vmsh} $r/rooms.json > $r/rooms.txt 2>&1 &
nice venv/bin/python tool/tunnels.py $r $T/out/hit plan/tunnels-14.json plan/mine-14.json $r/tunnels.txt > $r/tunnels.log 2>&1 &
wait
exit
fi
if [ $PART = breaks ]; then
B=$T/team/breaker; [ -x $B/break-0132 ] || { echo "STOP: the breaker's program is missing"; exit 1; }
venv/bin/python $B/lay_open.py $w $r/open.vmsh all; cp $r/world.places $r/open.places; cp $r/world.ways $r/open.ways
(nice venv/bin/python tool/watercheck.py $r $T/out/hit plan/front-14.json > $r/watercheck.txt 2>&1; nice venv/bin/python tool/planwalk.py $r $T/out/hit plan/front-14.json > $r/planwalk.txt 2>&1) &
(nice venv/bin/python tool/lines.py $r/open.vmsh $r/open.ways $r/lines.txt $T/out/hit > /dev/null 2> $r/lines.log || echo "STOP: the body check on the lines failed" >> $r/lines.txt) &
(nice $B/break-cross ${w%.vmsh} $r > $r/cross.txt 2>&1; nice venv/bin/python tool/crossowner.py $r ${BEFORE:-$T/out/cross8} >> $r/cross.txt 2>&1) &
for c in joins walk; do m=$w; [ $c = walk ] && m=$r/open.vmsh; (nice $B/break-0132 $c $m $r/break-$c plan=$r/plan.json shots=0 show=40 > $r/break-$c.txt 2>&1; echo done >> $r/break-$c.txt) & done
(BREAK_THREADS=5 nice $B/break-stand walk $r/open.vmsh $r/break-stand plan=$r/plan.json stand=only > $r/break-stand.txt 2>&1; for s in stand stand2; do [ -s $r/break-stand/$s.f32 ] || echo "STOP: $s.f32 is missing" >> $r/break-stand.txt; done) &
(bash $HOME/.t3/scratch/vesper-reach/Build/reach/check.sh $(realpath $r) $(basename $(realpath $r)) > $r/reach.txt 2>&1; e=$?; [ $e = 0 ] || echo "STOP: reach check ended with $e" >> $r/reach.txt) &
wait
exit
fi
if [ $PART = pack ]; then
cp plan/seats/windows-*.json $r/ || { echo "STOP: no window seat lists, towers would stay without glass"; exit 1; }
[ -s $r/crenels.json ] || nice venv/bin/python tool/crenels.py ${w%.vmsh} $r/crenels.json > $r/crenels.txt 2>&1
bash tool/mark.sh $r > $r/mark.txt 2>&1 || { cat $r/mark.txt; echo "STOP: no mark of the plan, world.form would be refused"; exit 1; }
(nice venv/bin/python ${NEEDS:-$HOME/.t3/scratch/vesper-reach/Build/Join34/in/masonry-needs/needs.py} $r $r/site/Site.swift $r/needs-masonry.txt > $r/needs.log 2>&1 || echo "STOP: the check for Masonry failed" >> $r/needs-masonry.txt) &
(BREAK_THREADS=6 nice $T/out/inside $w $r/world.inside > $r/inside.txt 2>&1; FORM_THREADS=6 nice $PWD/out/levels $w $r $r/world.form > $r/levels.txt 2>&1; nice $T/out/lev/formcheck $r/world.form >> $r/levels.txt 2>&1; nice venv/bin/python tool/querycheck.py $r/world.form $w $T/out/hit > $r/querycheck.txt 2>&1; venv/bin/python tool/eyes.py $w $r/views.txt $T/out/hit $r/views-set.txt; venv/bin/python tool/count.py $r/world.form $r/views-set.txt 1940 > $r/count.txt 2>&1; mkdir -p out/tmp; TMPDIR=$PWD/out/tmp nice venv/bin/python tool/seen.py $r/world.form $w $r/views-set.txt $T/out/hit 1940 > $r/seen.txt 2>&1)
wait
exit
fi
v=$T/out/view6
W=$PWD/out/whole.vmsh; venv/bin/python tool/whole.py $w $W || W=$w
far="overview high_east high_north south south_west south_east east west north_west north top far"
near="stand_valley stand_crown stand_west_gate stand_east stand_ravine stand_ditch stand_gorge stand_farm stand_mill stand_ward stand_west_ward stand_terrace stand_front stand_keep road_low spur ditch_front in_ditch"
foot="foot_front foot_ravine foot_gorge foot_ditch wall_foot wall_south tower_ravine parapet"
cut="cut_crown cut_keep cut_hall cut_wards cut_curtain"
s() { nice $v sheet $W "$@" --views $r/views.txt --threads 5 > /dev/null 2>> $r/show.log || echo "failed: $*"; }
one() { s $foot -o $r/sheet-feet.png; s $near -o $r/sheet-ground.png; s $far -o $r/sheet-far.png; s $cut -o $r/sheet-cuts.png; s overview south east north foot_front foot_ravine stand_ward stand_crown --wire -o $r/wire-sheet.png; sed "s#\.\./out/world.vmsh#$W#" scans/try/first.txt > scans/try/round-$n.txt; (cd scans; nice $v grid try/round-$n.txt --threads 5 -o ../$r/beside-real.png --size 960x600 > /dev/null 2>> ../$r/show.log); echo ONE; }
two() { for q in overview south south_west east north_west stand_crown foot_ravine foot_gorge stand_ditch; do nice $v shot $W $q --views $r/views.txt --threads 5 --size 1920x1200 -o $r/clay/$q.png > /dev/null 2>> $r/show.log; done; s $far --sun right -o $r/sheet-far-other-sun.png; s $near --sun right -o $r/sheet-ground-other-sun.png; s $foot --sun right -o $r/sheet-feet-other-sun.png; for q in overview south foot_ravine; do nice $v shot $W $q --wire --threads 5 --size 1920x1200 -o $r/wire/$q.png > /dev/null 2>> $r/show.log; done; echo TWO; }
one & two &
wait
A=$(cd $r && pwd); (cd ~/.t3/scratch/vesper-reach/Build/Join34/in/crowd/make; KEEP=1 bash grid.sh $A $A/floors > $A/grid.txt 2>&1 || echo "STOP: Crowd's grid failed" >> $A/grid.txt)
SPANS=$r/spans.txt nice venv/bin/python tool/feetcheck.py $w $T/out/hit tool/feet-ok.txt > $r/feetcheck.txt 2>&1 || echo "STOP: feet over daylight without a verdict" >> $r/feetcheck.txt
P=$r/site/Site.swift; [ -f $P ] || P=~/.t3/scratch/vesper-reach/Build/Join34/in/site/Site.swift; venv/bin/python tool/placecheck.py $r/floors/world.floors $P > $r/placecheck.txt 2>&1 || echo "STOP: a place of Site cannot be reached on foot" >> $r/placecheck.txt
