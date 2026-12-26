#!/bin/zsh
limit=$1; note=$2; shift 2
"$@" &
p=$!
for i in {1..$limit}; do kill -0 $p 2>/dev/null || break; sleep 1; done
if kill -0 $p 2>/dev/null; then
  sample $p 2 -file "$note" > /dev/null 2>&1
  kill $p
  exit 124
fi
wait $p
