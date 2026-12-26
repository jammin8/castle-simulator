#!/bin/zsh
set -u
cd "${0:A:h:h:h}"
n=$1 job=$2; shift 2
mkdir -p Build/QA/$n/logs
log=Build/QA/$n/logs/${job}${TAG:-}.txt
QA_LANE=1 OS_ACTIVITY_DT_MODE=1 LIMIT=${LIMIT:-110} Tools/render.sh picture ${QA:-Build/QA/$n/${KIND:-plain}/qa} $job "$@" --siege > $log 2>&1
echo "$job exit $? log $log"
grep -v "samplers" $log | tail -${TAIL:-20} | cut -c1-240
