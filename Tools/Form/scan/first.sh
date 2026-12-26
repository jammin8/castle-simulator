#!/bin/bash
cd "$(dirname "$0")/.."
one() {
  n=$1
  f=$(ls raw/$n/mesh.glb raw/$n/mesh.obj raw/$n/file-*.glb 2>/dev/null | head -1)
  nice py/bin/python -I scan/glb.py "$f" "real/$n.vmsh" 2>&1 | tail -1
  read -r a b c d e g h i j k < <(nice bin/view check "real/$n.vmsh" | awk '/^box/{print $2,$3,$4,$6,$7,$8}' | tr -d ',')
  python3 - "$n" "$a" "$b" "$c" "$d" "$e" "$g" <<'P'
import sys
n=sys.argv[1]; x0,y0,z0,x1,y1,z1=map(float,sys.argv[2:8])
r=max(x1-x0,z1-z0); m=(y0+y1)/2
open(f"real/{n}.vmsh.views","w").write("\n".join([f"area 0 0 {r*.3:.3f}"]+[f"{k} fly {a*r*.75:.4f} {m+r*.35:.4f} {b*r*.75:.4f} 0 {m:.4f} 0 40" for k,a,b in (("north",0,-1),("east",1,0),("south",0,1),("west",-1,0))]+[f"top fly 0 {y1+r*1.2:.4f} 0.01 0 {m:.4f} 0 40"])+"\n")
P
  nice bin/view sheet "real/$n.vmsh" all --man no --threads 2 -o "out/$n.png" 2>&1 | tail -1
}
export -f one
printf '%s\n' "$@" | xargs -P 3 -I{} bash -c 'one {}'
