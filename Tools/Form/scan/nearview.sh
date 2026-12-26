#!/bin/bash
set -u
w=$1; now=$2; bank=$3; out=$4; eye=$5; cell=${6:-0.035}
cd "$(dirname "$0")/../near" || exit 1
nice ./near "$w" "$now" "$bank" "$out" "$eye" 26 "$cell" 1 | tail -1
cp "${w%.vmsh}.names" "${out%.vmsh}.names"
