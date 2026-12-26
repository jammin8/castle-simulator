#!/bin/bash
cd "$(dirname "$0")/.."
while read -r n z t x y; do
  [ -f "raw/$n/note.json" ] && continue
  while [ "$(jobs -rp | wc -l)" -ge 3 ]; do sleep 0.5; done
  nice py/bin/python -I scan/fetch_copc.py "raw/$n" "$x" "$y" 220 "https://data.geopf.fr/telechargement/download/LiDARHD-NUALID/NUALHD_1-0__LAZ_LAMB93_$z/LHD_FXX_${t}_PTS_LAMB93_IGN69.copc.laz" 2>&1 | tail -2 &
done < france.txt
wait
echo finished
