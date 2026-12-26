import glob, hashlib, os
out = []
for f in sorted(glob.glob("now/*")) + ["land.vmsh", "ways.json", "water.json", "water15.py", "sheet-15-last.png", "pic-floor.png", "pic-walls.png", "pic-north.png", "checks.txt", "sight.txt", "r15.json", "relief15.py", "mesh15.py", "build15.py", "mend.py", "tracks.py", "mesh.py", "same.py", "chk.py", "hand.py"]:
    if os.path.exists(f): out.append(hashlib.sha256(open(f, "rb").read()).hexdigest() + "  " + f)
    else: print("missing", f)
open("SUMS.txt", "w").write("\n".join(out) + "\n"); print(len(out), "files")
