#!/bin/bash
set -u
cd ~/.t3/scratch/vesper-form/scans
get() {
  d=raw/try-$1; [ -s $d/mesh.glb ] && [ $(stat -c %s $d/mesh.glb) -gt 900000 ] && return; mkdir -p $d || return
  curl -s -m 60 -A scan-fetch/1.0 -o $d/record.json https://zenodo.org/api/records/$1
  u=$(py/bin/python -I -c 'import json,sys; print([f["links"]["self"] for f in json.load(open(sys.argv[1]))["files"] if f["key"].endswith(".glb")][0])' $d/record.json)
  curl -s -L -m 100 -A scan-fetch/1.0 -o $d/mesh.glb "$u"; echo "$1 $(stat -c %s $d/mesh.glb)"
}
export -f get
printf '%s\n' "$@" | xargs -P 3 -I{} bash -c 'get {}'
