n=$1; cd ~/.t3/scratch/vesper-form; R=fifteen/rounds15/$n; mkdir -p $R fifteen/logs; rm -f $R/CHK $R/floors.log fifteen/logs/join-$n.log
LAND15=team/valley/r15f bash stage15.sh > fifteen/logs/stage-$n.log 2>&1 || { echo "JOIN FAILED stage" > fifteen/logs/join-$n.log; exit 1; }
cp in15/widepath.py in15/clearwidth.py in15/fansight.py in15/tools/*.py fifteen/tool/; cp in15/tools/feet-ok.txt fifteen/tool/
for f in sect3t3 chk15t3; do sed "s#rounds15/t3#rounds15/$n#g; s#join-t3#join-$n#g" in15/$f.sh > in15/$f-$n.sh; done
cd fifteen; ../out/now bash $PWD/join.sh > logs/join-$n.log 2>&1
bash ../in15/sect3t3-$n.sh; bash ../in15/chk15t3-$n.sh
