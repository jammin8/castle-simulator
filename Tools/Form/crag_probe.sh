cd $HOME/.t3/scratch/vesper-form/team/rock && export PATH=$PWD/Build/Form/venv/bin:$PATH OMP_NUM_THREADS=4 OPENBLAS_NUM_THREADS=4 CRAG_PROBE="$2" CRAG_FRAME=
python Tools/Form/crag_build.py probe $1
