#!/bin/zsh
set -eu
cd "${0:A:h:h:h}"
Tools/far.sh places 'export RIVER_NEXT=1; nice python Tools/Form/river_next.py | tail -3; nice python Tools/Form/wild_try.py ground; nice python Tools/Form/river_check.py "" ~/.t3/scratch/vesper-form/land; mkdir -p Build/Form/try/wild; md5sum Tools/Form/river_next.py | cut -c1-32 > Build/Form/try/wild/river.pass; cp Build/Form/river-lines.txt Build/Form/river-calm.txt Build/Form/river-trods.json Build/Form/water.json Build/Form/try/wild/ 2>/dev/null || true'
[ "$(cat Build/Form/try/wild/river.pass)" = "$(md5 -q Tools/Form/river_next.py)" ] || { echo "river_next.py changed since the check"; exit 1; }
cp Tools/Form/river_next.py Tools/Form/river.py.new && mv Tools/Form/river.py.new Tools/Form/river.py
echo "river.py replaced"
