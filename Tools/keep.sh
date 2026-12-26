#!/bin/zsh
cd "${0:A:h:h}" || exit 1
store=Build/History; mkdir -p $store || exit 1
past=($store/2*(N/)); last=${past[-1]:-}
[ -n "$last" ] && [ -z "$1" ] && [ $(( $(date +%s) - $(stat -f %m $last) )) -lt 240 ] && exit 0
small=(Sources/*.swift(NL-120)); names=${(j: :)${small:t:r}}
odd=(); for n in ${=names}; do [ -n "$last" ] && [ -f $last/Sources/$n.swift ] && [ $(stat -f %z $last/Sources/$n.swift) -gt 1000 ] && odd+=($n); done
[ ${#odd} -gt 0 ] && print "WARNING: these sources shrank to almost nothing: $odd (last good copy in $last/Sources)"
now=$store/$(date +%Y%m%d-%H%M%S); mkdir -p $now || exit 1
rsync -a ${last:+--link-dest=$PWD/$last} --include='/Sources/***' --include='/Tests/***' --include='/Tools/***' --include='/Build/' --include='/Build/*.txt' --include='/Build/*.md' --include='/Build/Patches/***' --include='/Build/Form/' --include='/Build/Form/*.json' --include='/Build/Form/*.md' --exclude='*' ./ $now/
touch $now
all=($store/2*(N/)); (( ${#all} > 60 )) && for d in ${all[1,-61]}; do h=${${d:t}[1,11]}; first=($store/$h*(N/)); [ "$d" = "$first[1]" ] || rm -rf $d; done
exit 0
