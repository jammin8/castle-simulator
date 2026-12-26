#!/bin/zsh
set -u
cd "${0:A:h:h:h}"
n=$1; shift
for job in "$@"; do
  name=${job%% --out=*}; name=${name// /_}; name=${name//--/}
  TAG=${name#${job%% *}} TAIL=${TAIL:-3} zsh Tools/qa/show.sh $n ${=job}
done
