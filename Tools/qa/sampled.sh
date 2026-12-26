#!/bin/zsh
bin=$1 out=$2 after=$3; shift 3
$bin "$@" > $out.txt 2>&1 &
p=$!
sleep $after
sample $p 4 1 -mayDie -file $out.sample > /dev/null 2>&1
wait $p
echo "exit $?"
grep -E "FPS|timer" $out.txt
