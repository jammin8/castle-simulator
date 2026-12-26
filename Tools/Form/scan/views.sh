n=$1; shift
cd ~/.t3/scratch/vesper-form/scans
read -r a b c d e g < <(nice bin/view check "real/$n.vmsh" | awk '/^box/{print $2,$3,$4,$6,$7,$8}' | tr -d ',')
python3 - "$n" "$a" "$b" "$c" "$d" "$e" "$g" <<'P'
import sys
n=sys.argv[1]; x0,y0,z0,x1,y1,z1=map(float,sys.argv[2:8])
r=max(x1-x0,z1-z0,(y1-y0)); m=(y0+y1)/2; cx,cz=(x0+x1)/2,(z0+z1)/2
open(f"real/{n}.vmsh.views","w").write("\n".join([f"area {cx:.2f} {cz:.2f} {r*.3:.3f}"]+[f"{k} fly {cx+a*r*.95:.3f} {m+r*.35:.3f} {cz+b*r*.95:.3f} {cx:.3f} {m:.3f} {cz:.3f} 40" for k,a,b in (("north",0,-1),("east",1,0),("south",0,1),("west",-1,0))]+[f"top fly {cx:.3f} {y1+r*1.2:.3f} {cz+.01:.3f} {cx:.3f} {m:.3f} {cz:.3f} 40"])+"\n")
P
nice bin/view sheet "real/$n.vmsh" all --man no --threads 2 -o "out/$n.png" 2>&1 | tail -1
