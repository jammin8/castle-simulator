#!/bin/bash
name=$1; zone=$2; seed=${3:-1}; shift 3; root=$HOME/.t3/scratch/vesper-form/team/rock; cd $root || exit 1
o=${SQUARES:-$root/r15/squares}/$name; mkdir -p $o; ground=${GROUND:-../valley/r15f}
Build/Form/venv/bin/python Tools/Form/crag_roads.py $ground $o/ways.txt || exit 1
export ROADS=$o/ways.txt
export OMP_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1 MASS=1 KNOB=0 WORN=${WORN:-1.4} BLUR=.35 FRESH=.2 BACK=${BACK:-4.5} FORE=${FORE:-2.2} PACKS=${PACKS:-3,9} TALL=${TALL:-.8} FACET=${FACET:-4} RUNOUT=${RUNOUT:-13} LEDGES=${LEDGES:-.55} EDGE=${EDGE:-.3} DEEP=${DEEP:-4,10} BIG=${BIG:-14,20} WIDE=${WIDE:-3.5,8} GULLY=${GULLY:-1.8,4.2} OPEN=${OPEN:-.5,1.8} SLAB=${SLAB:-.35} BUSY=${BUSY:-.35} QUIET=${QUIET:-3,8} THINBED=${THINBED:-.15,.75} RUNS=${RUNS:-.55} LEANS=${LEANS:-.16} BROKEN=${BROKEN:-.5} THIN=${THIN:-.45} FADE=${FADE:-17} WAYFADE=${WAYFADE:-6} VOX=${VOX:-.12} TRI=${TRI:-90000}
nice Build/Form/venv/bin/python -W ignore Tools/Form/crag_flank.py $ground/now $o/$name.vmsh $o/$name-cut.vmsh $zone $seed "$@" > $o/log.txt 2>&1; tail -n 2 $o/log.txt | cut -c1-200; [ -s $o/$name.vmsh ] && echo "SQUAREDONE $name" || echo "SQUAREFAILED $name"
