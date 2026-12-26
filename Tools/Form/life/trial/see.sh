set -u
L=$(dirname "$0")
bash $L/check.sh > big/check.txt 2>&1 &
bash $L/look.sh > big/look.txt 2>&1
wait
cat big/look.txt big/check.txt
