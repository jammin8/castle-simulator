import json, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.realpath(__file__)))
COMPILERS = {"swift-frontend", "metal", "metal-as", "metallib", "clang", "clang++", "ld", "ld-prime", "cc1plus", "air-lld"}
SHELLS = {"zsh", "bash", "sh", "ssh", "lockf", "timeout", "env", "nice", "sleep", "claude", "node", "git", "rg", "grep", "tail", "rsync", "caffeinate", "swift-driver", "swiftc", "xcrun"}
BUSY = 40.0


def run(line):
    return subprocess.run(line, capture_output=True, text=True, errors="replace").stdout


def processes():
    exe = {}
    for l in run(["/bin/ps", "axwwo", "pid=,comm="]).splitlines():
        pid, _, path = l.strip().partition(" ")
        exe[int(pid)] = path.strip()
    out = {}
    for l in run(["/bin/ps", "axwwo", "pid=,ppid=,etime=,%cpu=,rss=,command="]).splitlines():
        f = l.split(None, 5)
        if len(f) == 6: out[int(f[0])] = dict(parent=int(f[1]), age=f[2], cpu=float(f[3]), mb=int(f[4]) / 1024, line=f[5], exe=exe.get(int(f[0]), ""))
    return out


def folders(pids):
    if not pids: return {}
    out, at = {}, None
    for l in run(["/usr/sbin/lsof", "-a", "-d", "cwd", "-Fpn", "-p", ",".join(map(str, pids))]).splitlines():
        if l[:1] == "p": at = int(l[1:])
        elif l[:1] == "n" and at: out[at] = l[1:]
    return out


def above(table, pid):
    out, at = [], table[pid]["parent"]
    while at in table and at > 1 and len(out) < 60:
        out.append(at)
        at = table[at]["parent"]
    return out


def lane(table, line):
    held = [m.group(1) for p in line for m in re.finditer(r"(?:^|\s)\S*?Build/([\w.]+)\.lock\b", table[p]["line"]) if os.path.basename(table[p]["exe"]) == "lockf"]
    return held[0] if held else None


def kind(p):
    name = os.path.basename(p["exe"])
    if name in COMPILERS: return "compile"
    if name in SHELLS: return None
    if name.lower().startswith("python"): return "script" if p["cpu"] >= BUSY else None
    path = p["exe"]
    if "/" not in path or name.startswith("npm") or path.startswith(("npm ", "(")): return None
    if "/Applications/" in path and "esper" in name: return "own game"
    if path.startswith(("/System/", "/usr/", "/bin/", "/sbin/", "/Library/", "/Applications/", "/opt/")): return None
    if ROOT in path or not path.startswith("/") or path.startswith(("/tmp/", "/private/tmp/")): return "game or test"
    return None


def source(table, line):
    for p in line:
        text = table[p]["line"]
        if os.path.basename(table[p]["exe"]) in ("zsh", "bash", "sh") and "shell-snapshots" not in text and re.search(r"\.sh\b", text): return text
    for p in line:
        m = re.search(r"eval '(.*)", table[p]["line"], re.S)
        if m: return re.sub(r"^(\s*(cd \S+|export \S+)\s*(;|&&|\\012|\n)\s*)+", "", m.group(1).replace("'\"'\"'", "'"))
    return "started on its own" if not line else table[line[0]]["line"]


def sort(table, places):
    strays, held, owned = [], {}, []
    for pid, p in table.items():
        what = kind(p)
        if not what: continue
        line = above(table, pid)
        if what == "own game": owned.append((pid, p)); continue
        name = lane(table, line)
        if name: held.setdefault(name, []).append((what, pid, p)); continue
        places.want(pid, line)
        strays.append((what, pid, p, line))
    seen = places.read()
    ours = []
    for what, pid, p, line in strays:
        text = " ".join([p["line"], p["exe"], seen.get(pid, "")] + [table[q]["line"] + " " + seen.get(q, "") for q in line])
        if ROOT in text or os.path.basename(ROOT) in text or "vesper" in text: ours.append((what, pid, p, line, seen.get(pid, "?")))
    return sorted(ours, key=lambda s: -s[2]["cpu"]), held, owned


class Places:
    def __init__(self): self.pids = set()
    def want(self, pid, line): self.pids |= {pid, *line}
    def read(self): return folders(sorted(self.pids))


class Given(Places):
    def __init__(self, known): self.known = known; super().__init__()
    def read(self): return self.known


def short(text, wide):
    text = re.sub(r"\s+", " ", text.replace(ROOT + "/", "").replace("\\012", " "))
    return text if len(text) <= wide else text[:wide - 3] + "..."


def show(table, places):
    strays, held, owned = sort(table, places)
    load = run(["/usr/sbin/sysctl", "-n", "vm.loadavg"]).strip(" {}\n")
    swap = re.search(r"used = (\S+)", run(["/usr/sbin/sysctl", "-n", "vm.swapusage"]))
    print(f"load {load}   swap {swap.group(1) if swap else '?'}")
    for name, jobs in sorted(held.items()):
        print(f"lane {name:10} {len(jobs):2} processes, {sum(j[2]['cpu'] for j in jobs) / 100:4.1f} cores, {sum(j[2]['mb'] for j in jobs) / 1024:4.1f} GB: {short(jobs[0][2]['line'], 90)}")
    counted = {j[1] for jobs in held.values() for j in jobs} | {s[1] for s in strays} | {pid for pid, _ in owned}
    rest = {}
    for pid, p in table.items():
        if pid not in counted:
            name = os.path.basename(p["exe"].split(" ")[0] if p["exe"].startswith("npm") else p["exe"])
            rest[name] = rest.get(name, 0) + p["cpu"] / 100
    top = sorted(rest.items(), key=lambda r: -r[1])[:5]
    print(f"everything else {sum(rest.values()):4.1f} cores: " + ", ".join(f"{n} {c:.1f}" for n, c in top))
    for pid, p in owned: print(f"the user's own game, leave it alone: {pid} {short(p['line'], 90)}")
    if not strays:
        print("no run of the game, test or compile outside the lanes")
        return 0
    print(f"\nOUTSIDE THE LANES: {len(strays)} processes, {sum(s[2]['cpu'] for s in strays) / 100:.1f} cores, {sum(s[2]['mb'] for s in strays) / 1024:.1f} GB")
    for what, pid, p, line, place in strays:
        print(f"  {what:12} pid {pid:<6} {p['cpu']:5.0f}% {p['mb'] / 1024:4.1f} GB, running {p['age']}: {short(p['line'], 120)}")
        print(f"               from {short(source(table, line), 130)}")
        print(f"               in   {short(place, 130)}")
    return 1


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] in ("-h", "--help"):
        print("usage: Tools/strays.sh\nLists runs of the game, tests, compiles and busy scripts that hold no lane, and what each lane is doing. It never stops anything. Exit 1 if there is one.")
        sys.exit(0)
    sys.exit(show(processes(), Places()))
