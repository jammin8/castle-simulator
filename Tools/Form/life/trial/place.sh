set -u
L=$(dirname "$0")
out=Build/Form/try/life; mkdir -p big $out
base=${FROM:-$(ls -t ~/.t3/scratch/vesper-form/rounds/round-*/world.vmsh | head -1)}
from="$base $(md5sum < $L/crop.py)"
if [ "$(cat big/castle.from 2>/dev/null)" != "$from" ]; then
  python $L/crop.py $base big/castle.vmsh -80,82,-130,28 && echo "$from" > big/castle.from
  gzip -1 -c big/castle.vmsh > $out/castle.vmsh.gz; cp big/castle.{names,places,ways} $out/
fi
echo "base: $from"
export LIFE_GO_ON=1; [ "$(basename $L)" = life ] || export LIFE_NEXT=$(basename $L)
/usr/bin/time -f "%e s, %U s of processor, %M KB" python -u Tools/Form/parts/life.py big/castle.vmsh big/life.copies views=big/views.txt ${PACK:+pack=big/life.bin} || exit 1
[ -z "${PACK:-}" ] || cp big/life.bin big/life.json $out/
cp big/life.copies big/things.json big/views.txt $out/
bash $L/check.sh > big/check.txt 2>&1 &
bash $L/look.sh > big/look.txt 2>&1
wait
cat big/look.txt big/check.txt; cp big/check.txt big/look.txt $out/
