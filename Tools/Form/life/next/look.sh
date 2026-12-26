set -u
L=$(dirname "$0")
out=Build/Form/try/life/v; mkdir -p $out
V=~/.t3/scratch/vesper-form/scans/bin/view
[ big/town.vmsh -nt big/life.copies ] || python $L/bake.py big/castle.vmsh big/life.copies big/town.vmsh || exit 1
grep -E "${PICK:-.}" ${VIEWS:-big/views.txt} | while read -r v; do
  timeout 100 $V shot big/town.vmsh "$v" -o $out/${v%% *}.png --threads 4 --fast --size ${SIZE:-1500x950} > big/view.txt 2>&1 || { echo "no picture $v"; tail -3 big/view.txt; }
done
ls -la $out | tail -20
