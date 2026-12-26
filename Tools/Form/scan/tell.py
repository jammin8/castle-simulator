import json, sys
for p in sys.argv[1:]:
    d = json.load(open(p))
    print(d["mesh"], "scale", d["scale"], "edge", d["edge"])
    for i, w in enumerate(d["walls"]):
        b = w["bend_along"]
        print(i, w["centre"], w["wide"], w["tall"], "seen", w["seen"], "bat", w["batter"], "rms", w["plane_rms_mm"], "sw", w["swell_rms_mm"], w["swell_range_mm"], "rel", w["relief_rms_mm"], "pit", w["pit_p95_mm"], w["pit50_share"], "holes", w["hole_count"], w["holes"] and {k: w["holes"][k] for k in ("rows", "gap", "uneven", "off_line_mm", "size")}, "bend1", b.get("1.0", [0, 0])[:2])
    for f in d["feet"]:
        print("foot", f["face"], f["length"], f["range_mm"], f["fall_deg"], f["jumps_per_10m"], {k: v[:2] for k, v in f["bend"].items()})
    for c in d["corners"]:
        print("corner", c["faces"], c["tall"], "rms", c["rms_mm"], c["range_mm"], "blunt", c["blunt_mm"], {k: v[:2] for k, v in c["bend"].items()})
    for t in d["tops"]:
        print("top", t["face"], t["length"], "ragged", t.get("ragged_rms_mm"), t.get("merlons"), {k: v[:2] for k, v in t["bend"].items()})
    for k, v in d.get("ground", {}).items():
        print("ground", k, v)
