#!/bin/zsh
cd "${0:A:h:h:h}"
n=$1; shift
for one in "$@"; do
  seat=${one%-*} way=${one#*-}
  JOB=lead TAG=-$one LIMIT=600 python3 Tools/qa/night.py $n --$seat --way=$way --seed=7 --out=Build/QA/$n/lead-$one
done
