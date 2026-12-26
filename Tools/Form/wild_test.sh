set -u
root=${FORM_ROOT:-Build/Form}; m=$root/wildwork/whole.vmsh; o=Build/Form/try/wild; t=$root/wildwork; mkdir -p $o
[ $t/check -nt Tools/Form/check.cpp ] || g++ -std=c++20 -O2 -w -pthread Tools/Form/check.cpp -o $t/check
[ $t/break -nt Tools/Form/break.cpp ] || g++ -std=c++17 -O2 -w -pthread Tools/Form/break.cpp -o $t/break
nice python -u Tools/Form/wild_full.py whole -250,250,-300,250 .5 2>&1 | grep -v "place/stones"
FORM_CHECK=$t/check nice python Tools/Form/check.py $m $o/joins.md $root/water.json > /dev/null 2>&1
BREAK_THREADS=3 nice $t/break walk $m $t/walk plan=Build/Form/plan.json > $o/walk.txt 2>&1; cp $t/walk/faults.tsv $o/faults.tsv
sed -n '/not cliff$/,/^$/p' $o/joins.md; grep "stations dry" $o/joins.md; awk -F'\t' '$2!="walk.road"{print $2,$3,$4,$5,$6,$7,$8,$9,$10}' $o/faults.tsv | cut -c1-330
