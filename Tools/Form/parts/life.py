import json, os, sys, time
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "life", *([os.environ["LIFE_NEXT"].replace("1", "next")] if os.environ.get("LIFE_NEXT") else [])))


def shapes():
    import importlib
    for n in ("stores", "carts", "timber", "works", "defence", "built", "rooms"):
        importlib.import_module(n)
    import use
    use.settle()


def fill(y):
    import town, walls, inside
    t = time.time()
    for part in (town, walls, inside):
        if part.__name__ in os.environ.get("LIFE_ONLY", part.__name__).split(","):
            part.all(y)
            y.say(f"{part.__name__}: {sum(q is not None for q in y.puts)} copies, {time.time() - t:.0f} s")


def ward(k):
    import contextlib, io
    y = YARD[0]
    log = io.StringIO()
    with contextlib.redirect_stdout(log), contextlib.redirect_stderr(log):
        y.enter(k)
        fill(y)
    return k, log.getvalue(), y.groups, [(q.form.name, q.form.variant, q.M, q.o, q.group, q.mode) for q in y.puts if q is not None], dict(y.failed)


YARD = []


def furnish(path):
    import yard, multiprocessing
    shapes()
    y = yard.Yard(path)
    want = [k for k, n in enumerate(y.WARDS) if n in os.environ.get("LIFE_WARDS", ",".join(y.WARDS)).split(",")]
    if os.environ.get("LIFE_BOX"):
        fill(y)
        return y
    YARD[:] = [y]
    jobs = min(int(os.environ.get("LIFE_JOBS", "4" if sys.platform == "linux" else "1")), len(want))
    order = sorted(want, key=lambda k: (1, 4, 2, 0, 3, 5, 6).index(k))
    t = time.time()
    if jobs > 1:
        with multiprocessing.get_context("fork").Pool(jobs, maxtasksperchild=1) as pool:
            back = list(pool.imap_unordered(ward, order, chunksize=1))
    elif len(order) == 1:
        back = [ward(order[0])]
    else:
        raise SystemExit("life: name one ward in LIFE_WARDS, or run several jobs")
    y.puts, y.groups, y.core = [], [], None
    for k, log, groups, puts, failed in sorted(back):
        print(f"== {y.WARDS[k]}: {len(puts)} copies\n{log}", end="", flush=True)
        at = len(y.groups)
        y.groups += groups
        for name, v, M, o, group, mode in puts:
            q = yard.Put()
            q.form, q.M, q.o, q.group, q.mode, q.on, q.note, q.solid = y.form(name, v), M, o, None if group is None else group + at, mode, None, None, None
            p = q.form.hull @ M.T + o
            q.poly, q.y0, q.y1, q.index = yard.hull2(p[:, [0, 2]]), float(p[:, 1].min()), float(p[:, 1].max()), len(y.puts)
            y.puts.append(q)
    y.say(f"all wards: {len(y.puts)} copies in {time.time() - t:.0f} s")
    if os.environ.get("LIFE_TIDY", "1") == "1":
        import tidy, traceback
        try:
            tidy.tidy(y)
        except Exception:
            if not os.environ.get("LIFE_GO_ON"):
                raise
            traceback.print_exc()
        y.say(f"tidy: {time.time() - t:.0f} s")
    return y


def table(y):
    import kit
    import levels
    import numpy as np
    out = {}
    for q in y.puts:
        if q is not None:
            out.setdefault((q.form.base, q.form.variant), []).append(q)
    rows = []
    for (name, v), puts in sorted(out.items()):
        form = puts[0].form
        kind = int(np.bincount(form.stuff).argmax())
        p, f, _ = levels.slim((form.p - form.t) @ form.R, form.f, form.stuff)
        rows.append(dict(name=f"life/{name}/{v}", part="life", kind=KIND.get(kit.STUFF[kind], "timber"), frames=[[round(c, 5) for c in q.frame()] for q in puts], points=np.round(p, 4).tolist(), faces=f.tolist()))
    return rows


KIND = dict(timber="timber", bark="timber", iron="lead", stone="dressed", earth="soil", sand="gravel", lime="gravel", ash="soil", thatch="thatch", straw="thatch", water="bed_shallow", cloth="roof", leather="roof", rope="roof", wicker="timber", clay="block", food="soil", wax="block", paper="roof", bone="block")


def main():
    plain = [a for a in sys.argv[1:] if "=" not in a]
    more = dict(a.split("=", 1) for a in sys.argv[1:] if "=" in a)
    path = plain[0]
    if not os.environ.get("LIFE_STRICT"):
        os.environ.setdefault("LIFE_GO_ON", "1")
    y = furnish(path)
    beside = path[:-5] + ".copies"
    old = [q for q in json.load(open(beside)) if q.get("part") != "life"] if os.path.exists(beside) else []
    rows = table(y)
    out = plain[1] if len(plain) > 1 else beside
    json.dump(old + rows, open(out + ".new", "w"))
    os.replace(out + ".new", out)
    import facts as things
    things.write(y, more.get("facts", os.path.dirname(os.path.abspath(out))))
    print(f"life: {sum(len(q['frames']) for q in rows)} copies of {len(rows)} shapes -> {out}")
    if "views" in more:
        import views
        views.write(y, more["views"])
    if "pack" in more:
        import pack
        made = pack.bake(more.get("cache", os.path.join(os.path.dirname(os.path.abspath(out)), "shapes")))
        pack.write(y, made, more["pack"])


if __name__ == "__main__":
    main()
