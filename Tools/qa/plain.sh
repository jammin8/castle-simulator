#!/bin/zsh
set -u
cd "${0:A:h:h:h}"
n=$1; shift
home=Build/QA/$n
mkdir -p $home/logs
name=smoke-$(date +%H%M%S)
OS_ACTIVITY_DT_MODE=1 LIMIT=${LIMIT:-90} Tools/render.sh picture $home/vesper --smoke "$@" > $home/logs/$name.txt 2>&1
code=$?
echo "exit $code log $home/logs/$name.txt"
grep -vE '^(view |FPS|timer|Input)' $home/logs/$name.txt | sed -E 's/^[0-9-]+ [0-9:.+-]+ [^ ]+\[[0-9:a-f]+\] *//' | sort | uniq -c | sort -rn | head -${LINES_SHOWN:-25} | cut -c1-300
grep -E '^(FPS|timer|Input)' $home/logs/$name.txt
grep -ciE 'shader|program_source|error' $home/logs/$name.txt
