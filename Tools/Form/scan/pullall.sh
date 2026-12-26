#!/bin/bash
cd "$(dirname "$0")/.."
xargs -P 4 -L 1 nice py/bin/python -I scan/pull.py < scan/list.txt
echo finished
