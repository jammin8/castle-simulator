import collections, os, sys
WHO = dict(crag="Rock sculptor", curtain="Fortress", towers="Towers", keep="Keep", wards="Wards", gates="Gates", farm="Outworks", places="Wild places", none="form lead (closed underside)", land="form lead")
def main():
    d = sys.argv[1]; before = sys.argv[2] if len(sys.argv) > 2 else None
    def read(p):
        own = collections.defaultdict(list)
        for r in open(os.path.join(p, "edges.tsv")).read().splitlines()[1:]:
            q = r.split("\t"); row = (q[1], q[3], float(q[4]), tuple(map(float, q[5:8])), q[0], q[2])
            for o in {q[0], q[2]}: own[o].append(row)
        return own
    own, old = read(d), read(before) if before and os.path.exists(os.path.join(before, "edges.tsv")) else {}
    out = ["# Edges that pass through another surface, by owner", "", "Aim: none deeper than 1 cm. Two parts that touch are joined into one solid, or one of them stops at the other. An edge between two owners counts for both.", "", "| Owner | Crossings | Deeper than 1 cm | Round before | Pieces |", "|---|---|---|---|---|"]
    order = sorted(own, key=lambda o: -sum(r[2] > 10 for r in own[o]))
    for o in order: out.append(f"| {WHO.get(o, o)} | {len(own[o])} | {sum(r[2] > 10 for r in own[o])} | {sum(r[2] > 10 for r in old[o]) if o in old else '-'} | {len({frozenset(r[:2]) for r in own[o]})} |")
    for o in order:
        g = collections.defaultdict(list)
        for r in own[o]:
            if r[2] > 10: g[tuple(sorted(((r[4], r[0]), (r[5], r[1]))))].append(r)
        if not g: continue
        out += ["", f"## {WHO.get(o, o)}", "", "| Edges over 1 cm | Deepest | Place | Between |", "|---|---|---|---|"]
        for k, q in sorted(g.items(), key=lambda v: -len(v[1]))[:25]:
            t = max(q, key=lambda r: r[2]); a, b = k; out.append(f"| {len(q)} | {t[2] / 10:.0f} cm | ({t[3][0]:.1f}, {t[3][1]:.1f}, {t[3][2]:.1f}) | {a[1]}" + (" with itself |" if a == b else f" and {b[1]} |"))
        if len(g) > 25: out.append(f"| {sum(len(q) for q in g.values()) - sum(sorted((len(q) for q in g.values()), reverse=True)[:25])} | | | {len(g) - 25} more pairs, all in `edges.tsv` |")
    open(os.path.join(d, "cross.md"), "w").write("\n".join(out) + "\n"); print("\n".join(out[4:6 + len(order)]))
main()
