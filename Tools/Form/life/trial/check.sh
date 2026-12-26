set -u
L=$(dirname "$0")
mkdir -p Build/Form/try/life
/usr/bin/time -f "%e s, %M KB" python -u $L/check.py big/castle.vmsh big/life.copies > Build/Form/try/life/check.txt 2>&1
tail -90 Build/Form/try/life/check.txt
