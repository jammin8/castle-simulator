import sys, os, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import world as w
os.environ["GATEHOUSES"] = sys.argv[1]
W = w.World(); t = time.time(); w.build(["gates"], W)
for i in W.items:
    if i["op"] != "add": continue
    parts = sorted(i["solid"].decompose(), key=lambda q: -q.num_tri())
    print(i["piece"], i["solid"].status().name, i["solid"].num_tri(), "triangles", len(parts), "bodies")
    for q in parts[1:10]: print("   loose", q.num_tri(), [round(v, 2) for v in q.bounding_box()], round(q.volume(), 4))
print(len(W.copies), "copies", sum(c["solid"].num_tri() for c in W.copies), "triangles", f"{time.time() - t:.1f} s")
