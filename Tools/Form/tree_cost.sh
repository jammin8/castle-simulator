#!/bin/bash
n=$1; O=Build/Form/try/cost; R=$HOME/.t3/scratch/vesper-form/rounds/round-7; mkdir -p $O bin; export FORM_THREADS=4
g++ -std=c++20 -O2 -o bin/cost Tools/Form/treecost.cpp -lpthread || exit 1
./bin/cost $R Build/Form/try/plants/plants.bin $R/views.txt $O/$n.bin 3 meadow_melee
