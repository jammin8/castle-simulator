set -u
export RIVER_NEXT=1 OMP_NUM_THREADS=3 OPENBLAS_NUM_THREADS=3 PATH=$PWD/Build/Form/venv/bin:$PATH
nice python -u Tools/Form/river_next.py | tail -3
nice python -u Tools/Form/wild_try.py ground && nice python -u Tools/Form/river_check.py "" ~/.t3/scratch/vesper-form/land; mkdir -p Build/Form/try/wild
md5sum Tools/Form/river_next.py | cut -c1-32 > Build/Form/try/wild/river.pass; cp Build/Form/river-lines.txt Build/Form/river-calm.txt Build/Form/river-trods.json Build/Form/water.json Build/Form/try/wild/
nice python -u Tools/Form/wild_try.py jobs; echo DONE
