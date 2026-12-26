#!/bin/zsh
set -u
cd "${0:A:h:h:h}"
n=${1:?build number} part=${2:-all}
qa=Build/QA/$n/plain/qa logs=Build/QA/$n/logs
mkdir -p $logs
show() { zsh Tools/qa/show.sh $n "$@"; }
alone() { while [ -n "$(find Build/QUIET -newermt '-60 seconds' 2>/dev/null)" ]; do sleep 2; done; nice timeout -k 5 110 $qa "$@" --siege > $logs/${1}${TAG:-}.txt 2>&1; echo "$1 exit $?"; }
case $part in
  build) Tools/qa/build.sh $n plain ;;
  battles) alone proof --first=1 --last=12 --minutes=3; for k in "7" "7 --defend" "3" "4 --defend"; do TAG=-${k// --/} alone stuck --seed=${=k}; done ;;
  fog) for m in 0 4 22; do TAG=-$m show fog --minute=$m --minutes=2; done ;;
  film) LIMIT=720 show film --seconds=600 ;;
  quiet) Tools/qa/headless.sh $n "hands" "camera" "camera --random=1" "motion --minutes=60 --dt=0.0333" ;;
  people) Tools/qa/headless.sh $n "people --minute=6 --minutes=2" "people --minute=6 --minutes=4 --speed=4" "people --minute=25 --minutes=2" ;;
  sound) Tools/qa/headless.sh $n "listen --out=$logs/sound"; Build/QA/venv/bin/python Tools/qa/sound.py $logs/sound | tee $logs/sound.txt ;;
  screen) show restarts; show smooth; show windows ;;
  night) python3 Tools/qa/night.py $n ;;
  plain) Tools/qa/plain.sh $n --siege; Tools/qa/plain.sh $n ;;
  all) for p in build battles plain fog quiet people sound screen; do echo "### $p"; $0 $n $p; done ;;
esac
