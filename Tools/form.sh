#!/bin/zsh
cd "${0:A:h:h}" || exit 1
exec Tools/job.sh "$@"
