#!/bin/bash
n=$1; T=Build/Form/try/trees; mkdir -p $T bin; export FORM_THREADS=3
g++ -std=c++20 -O2 -o bin/tree Tools/Form/treeview.cpp -lpthread || exit 1
A="oak 7 9 4.2 0.42 3.2"; B="oak 12 13 7.6 1.0 2.4"; S="spruce 4 24 5.3 0.72 2.6"; S2="spruce 9 22 2.4 0.42 8"; S3="spruce 21 11 3.0 0.27 1.3"; K="birch 6 11 3.0 0.23 24"; K2="birch 11 13 3.0 0.24 0"; VK="700 900 42 18 1.6 5.8"; VR="700 760 42 16.5 1.6 5.6"; P="pine 3 15 6.4 0.66 4.4"; P2="pine 8 18 3.2 0.40 10"
VA="700 760 42 15.5 1.6 5.0"; VB="1000 750 50 17 1.6 7.4"; VS="620 900 42 36 1.6 11.8"; VP="800 760 46 21.5 1.6 7.6"; L="60 32"
d() { out=$1; shift; ./bin/tree "${@:1:6}" $T/$n-$out.ppm picture "${@:7}"; }
{
echo "d oak1 $A $VA $L"; echo "d oak1b $A $VA $L 0 2 >/dev/null"; echo "d oak2 $B $VB 200 25"; echo "d oak2b $B $VB 200 25 0 2 >/dev/null"; echo "d oaknear $A 900 900 42 5 1.6 2.2 $L >/dev/null"; echo "d oakfoot $A 900 700 42 3.2 1.5 0.5 $L >/dev/null"
echo "d spruce1 $S $VS $L"; echo "d spruce1b $S $VS $L 0 2 >/dev/null"; echo "d spruce2 $S2 $VS $L"; echo "d sprucenear $S 900 900 42 7 1.6 3.4 $L >/dev/null"; echo "d sprucewire $S $VS $L 0 1 >/dev/null"
echo "d pine1 $P $VP $L"; echo "d pine1b $P $VP $L 0 2 >/dev/null"; echo "d pine2 $P2 700 900 46 25 1.6 9.3 $L"; echo "d birch1 $K $VK $L 60"; echo "d birch1b $K $VK $L 60 2 >/dev/null"; echo "d birch2 $K2 $VK $L"; echo "d birchnear $K 900 900 42 5 1.6 2.4 $L >/dev/null"; echo "d spruce3 $S3 $VR $L"; echo "d spruce3b $S3 $VR $L 0 2 >/dev/null"; echo "d oakwire $A $VA $L 0 1 >/dev/null"; [ -n "${2:-}" ] && for x in "oak:$A" "oakbig:$B" "spruce:$S" "sprucewood:$S2" "pine:$P" "birch:$K"; do echo "./bin/tree ${x#*:} Build/Form/try/dump-${x%%:*}.bin dump >/dev/null"; done; echo "d pinenear $P 900 900 42 8 1.6 5.5 $L >/dev/null"
for k in oak spruce pine birch; do case $k in birch) t=$K; y=6;; oak) t=$A; y=5;; spruce) t=$S; y=11;; pine) t=$P; y=7;; esac; for z in 25 50 100 200; do for g in 11.25 22.5; do [ $z = 200 ] && echo "d turn-$k-$g $t 480 844 42 160 1.6 $y $L $g >/dev/null"; done; [ $z = 200 ] && echo "d turn-$k-0 $t 480 844 42 160 1.6 $y $L 0 >/dev/null"; for q in 1 1.05 1.35; do echo "d step-$k-$z-$q $t 480 844 42 $z 1.6 $y $L 0 0 $(python3 -c "print($z*$q)") >/dev/null"; done; done; echo "d half-$k-a $t 480 700 34 25 1.6 $y $L"; echo "d half-$k-b $t 480 700 34 25 1.6 $y $L 0 0 $(python3 -c "print(1100/(700/2/0.3057/25)*2)") >/dev/null"; done
} > bin/list.txt
export -f d; export n T; xargs -P 4 -I{} bash -c '{}' < bin/list.txt > bin/numbers.txt; cat bin/numbers.txt
python Tools/Form/tree_pair.py ref/oak-bare-2.jpg .06,.12,.95,.73 sky $T/$n-oak1.ppm $T/$n-oak1b.ppm $T/$n-pair-oak1.png 0.10
python Tools/Form/tree_pair.py ref/oak-bare-1.jpg 0,0,1,1 dark $T/$n-oak2.ppm $T/$n-oak2b.ppm $T/$n-pair-oak2.png 0.42
python Tools/Form/tree_pair.py ref/slope-spruce-larch-lone-pair.jpg .26,.40,.70,.875 dark $T/$n-spruce1.ppm $T/$n-spruce1b.ppm $T/$n-pair-spruce1.png 0.30
python Tools/Form/tree_pair.py ref/treeline-spruce-snags-tawny-grass.jpg .48,0,.84,.88 dark $T/$n-spruce3.ppm $T/$n-spruce3b.ppm $T/$n-pair-spruce3.png 0.42
python Tools/Form/tree_pair.py ref/birch-fog-1.jpg 0,.02,.90,.94 sky $T/$n-birch1.ppm $T/$n-birch1b.ppm $T/$n-pair-birch1.png 0.06
python Tools/Form/tree_pair.py ref/pine-1.jpg .34,0,1,.95 dark $T/$n-pine1.ppm $T/$n-pine1b.ppm $T/$n-pair-pine1.png 0.45
python - <<Y
import glob, os, numpy as np
from PIL import Image, ImageFilter
T="$T/$n-"
K=("oak","spruce","pine","birch")
for k in K:
    for g in ("11.25","22.5"):
        a,b=[np.asarray(Image.open(f"{T}turn-{k}-{q}.ppm").convert("L").filter(ImageFilter.GaussianBlur(1)),float) for q in ("0",g)]
        t=np.abs(a-b)[:560]; ys,xs=np.where(t>0); print(f"picture card {k} at 160 m seen {g} degrees off its baked side: mean {t[ys.min():ys.max()+1,xs.min():xs.max()+1].mean():.1f} worst {t.max():.0f}")
for k in K:
    for z in (25,50,100,200):
        for step in ('1.05','1.35'):
          a,b=[Image.open(f"{T}step-{k}-{z}-{q}.ppm").convert("L") for q in ("1",step)]
          A,B=[np.asarray(i,float) for i in (a,b)]; C,D=[np.asarray(i.filter(ImageFilter.GaussianBlur(2)),float) for i in (a,b)]
          box=np.abs(C-D)
          t=(np.abs(A-B)>0); ys,xs=np.where(t); s=box[ys.min():ys.max()+1, xs.min():xs.max()+1] if len(ys) else box
          print(f"step {k} at {z} m, distance x{step}: raw mean {np.abs(A-B)[ys.min():ys.max()+1, xs.min():xs.max()+1].mean():.1f}, blurred mean {s.mean():.1f} worst {s.max():.0f}, blended over 30% of the distance: worst {s.max()/30:.1f} per 1% walked, total brightness shift {A.mean()-B.mean():+.2f}")
w=Image.new('RGB',(480*8,700))
for i,k in enumerate(K):
    for j,h in enumerate('ab'): w.paste(Image.open(f'{T}half-{k}-{h}.ppm').convert('RGB'),(480*(2*i+j),0))
w.save(T+'half.png')
for f in glob.glob(T+"*.ppm"):
    if "step" not in f and "half-" not in f and "turn-" not in f: Image.open(f).save(f[:-3]+"png")
    os.remove(f)
Y
