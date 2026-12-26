#!/bin/zsh
set -eu
cd "${0:A:h}"
python3 -m py_compile next/hollow.py next/places.py next/wild*.py
for f in next/hollow.py next/wild*.py; do cp $f ${f:t}.new && mv ${f:t}.new ${f:t}; done
cp next/places.py parts/places.py.new && mv parts/places.py.new parts/places.py
echo "places, hollow and the wild files replaced"
