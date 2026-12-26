import hashlib, os, re, sys, time
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KEEP = os.path.join(ROOT, "Build", "Keep")
MAGIC = (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe")


def md5(path):
    with open(path, "rb") as f:
        return hashlib.md5(f.read()).hexdigest()


def trials():
    out = []
    for n in os.listdir(KEEP) if os.path.isdir(KEEP) else []:
        m = re.fullmatch(r"vesper-(\d+[a-z]*)", n)
        if m and os.path.isdir(os.path.join(KEEP, "src-" + m[1])) and not os.path.exists(os.path.join(ROOT, "Build", "Trial-" + m[1], "vesper.failed")):
            out.append((os.stat(os.path.join(KEEP, n)).st_mtime, m[1]))
    return [n for _, n in sorted(out, reverse=True)]


def built(w):
    try:
        if "/" in w and os.path.isfile(w) and os.access(w, os.X_OK):
            with open(w, "rb") as f:
                return f.read(4) in MAGIC and not os.path.realpath(w).startswith(("/usr/", "/bin/", "/opt/", "/System/"))
    except OSError:
        pass
    return False


def programs(words):
    out = [w for w in words if built(w)][:1]
    for w in words if not out else []:
        try:
            if os.path.isfile(w) and os.stat(w).st_size < 65536:
                with open(w, encoding="utf-8", errors="replace") as f:
                    for name in list(dict.fromkeys(re.findall(r"[\w./~@+-]*/[\w.+-]+", f.read())))[:300]:
                        out += [p for p in (os.path.expanduser(name), os.path.join(ROOT, name)) if built(p) and (os.path.basename(p).startswith("vesper") or os.path.isfile(p + ".files"))][:1]
        except OSError:
            pass
    return list(dict.fromkeys(out))


def origin(path, names):
    size = os.stat(path).st_size
    for n in names:
        kept = os.path.join(KEEP, "vesper-" + n)
        if os.stat(kept).st_size == size and md5(kept) == md5(path):
            return n, "it is that program"
    try:
        with open(path + ".files") as f:
            mine = {r.split()[1]: r.split()[0] for r in f if len(r.split()) > 1}
    except OSError:
        mine = {}
    if os.path.exists(path + ".files") and os.stat(path + ".files").st_mtime < os.stat(path).st_mtime - 60:
        mine = {}
    if len(mine) > 40:
        best = None
        for n in names[:12]:
            folder = os.path.join(KEEP, "src-" + n)
            there = {f for f in os.listdir(folder) if f.endswith(".swift")}
            odd = len(there ^ mine.keys()) + sum(md5(os.path.join(folder, f)) != mine[f] for f in there & mine.keys())
            if best is None or odd < best[0]:
                best = odd, n
        return best[1], f"{best[0]} of its {len(mine)} files are different from that trial, more from every newer one"
    born = os.stat(path).st_mtime
    return next((n for n in names if os.stat(os.path.join(KEEP, "vesper-" + n)).st_mtime <= born + 1), names[-1]), "judged by the time it was built"


def main():
    names, paths = trials(), programs(sys.argv[1:])
    if len(names) < 3 or not paths:
        return 0
    found = [(p, *origin(p, names)) for p in paths[:6]]
    fresh = names[:2] + [n for i, n in enumerate(names) if i > 1 and time.time() - os.stat(os.path.join(KEEP, "vesper-" + names[i - 1])).st_mtime < 2700]
    if any(base in fresh for _, base, _ in found):
        return 0
    path, base, why = found[0]
    print(f"LEFT THE LINE, nothing was run: {path} is from trial {base} ({why}). The newest are {names[0]} and {names[1]}. If the question is still open, ask it with Build/Keep/vesper-{names[0]} or a new build (Tools/app.sh stands on the last good trial). For a named before/after pair: KEEP=1 before the command", file=sys.stderr)
    return 76


if __name__ == "__main__":
    sys.exit(main())
