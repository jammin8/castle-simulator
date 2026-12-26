import hashlib, os, re, shutil, signal, subprocess, sys, tempfile, time
from concurrent.futures import ThreadPoolExecutor
sys.dont_write_bytecode = True
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
READY = os.path.join(ROOT, "Build", "Ready")
KEYS = ["owner", "base", "files", "parts", "needs", "replaces", "passed", "look"]
HELP = """usage: Tools/ready.sh <name> [--again]     tries one slip on the current base: FITS or NO with the reason
       Tools/ready.sh --all [--again]      tries every waiting slip, then all that fit together
A slip is Build/Ready/<name>/slip, at most eight lines:
owner: who made it
base: 33o
files: Build/Patches/a.patch@763ace35 /tmp/mine/Lens.swift@a7573db3   (patches and whole files; @ and the start of the md5)
parts: Mist Mist Water Lens          (lines for Parts.txt, several with ; between)
needs: other-slip                    (goes in first)
replaces: older-slip
passed: strict check, 12 nights
look: the bank by the river at minute 22 of the tour"""


class No(Exception):
    pass


def base():
    given = os.environ.get("BASE")
    path = os.path.realpath(given or os.path.join(ROOT, "Build", "Keep", "current"))
    if not os.path.isfile(os.path.join(path, "main.swift")):
        sys.exit(f"no base: {'BASE=' + given if given else 'Build/Keep/current is not set, run Tools/seen.sh <trial>'}")
    return path, given or os.path.basename(path).removeprefix("src-")


def md5(path):
    with open(path, "rb") as f:
        return hashlib.md5(f.read()).hexdigest()


def slip(name):
    path = os.path.join(READY, name, "slip")
    try:
        with open(path) as f:
            rows = [r.strip() for r in f if r.strip()]
    except OSError:
        raise No(f"there is no slip {path}")
    if len(rows) > 8:
        raise No(f"the slip has {len(rows)} lines, eight are allowed")
    out = {}
    for row in rows:
        key, _, value = row.partition(":")
        key = key.strip().lower()
        if key not in KEYS or key in out:
            raise No(f"line '{row[:60]}' does not start with one of " + ", ".join(KEYS) + ", each once")
        out[key] = value.strip()
    for key in ("owner", "base", "files", "look"):
        if not out.get(key):
            raise No(f"the slip has no line '{key}:'")
    items = []
    for word in re.split(r"[,\s]+", out["files"]):
        if not word:
            continue
        path, _, mark = word.partition("@")
        full = next((p for p in (os.path.join(READY, name, path), os.path.join(ROOT, path)) if os.path.isfile(p)), None)
        if not full:
            raise No(f"{path} is missing")
        have = md5(full)
        if len(mark) < 6:
            raise No(f"{path} has no md5 in the slip; it is now {path}@{have[:8]}")
        if not have.startswith(mark.lower()):
            raise No(f"{path} is another file than the slip says: {have[:8]}, not {mark[:8]}")
        items.append((path, full, have))
    out["items"] = items
    out["needs"] = [n for n in re.split(r"[,\s]+", out.get("needs", "")) if n and n not in ("-", "none")]
    out["replaces"] = [n for n in re.split(r"[,\s]+", out.get("replaces", "")) if n and n not in ("-", "none")]
    out["parts"] = [p.split() for p in out.get("parts", "").split(";") if p.split() and p.strip() not in ("-", "none")]
    return out


def state(name):
    try:
        with open(os.path.join(READY, name, "state")) as f:
            words = f.readline().rstrip("\n").split("\t")
        return words + [""] * (4 - len(words))
    except OSError:
        return ["HANDED", "", "", ""]


def write(name, *words):
    if os.environ.get("BASE") or not os.path.isdir(os.path.join(READY, name)):
        return
    path = os.path.join(READY, name, f".state.{os.getpid()}")
    with open(path, "w") as f:
        f.write("\t".join(str(w).replace("\t", " ").replace("\n", " ") for w in words) + "\n")
    os.replace(path, os.path.join(READY, name, "state"))


def patch(copy, full, *more):
    tries = [(copy, "1"), (copy, "0"), (os.path.join(copy, "Sources"), "1"), (os.path.join(copy, "Sources"), "0"), (os.path.join(copy, "Sources"), "2")]
    last = None
    for folder, strip in tries:
        with open(full) as f:
            done = subprocess.run(["patch", "-p" + strip, "-f", "--verbose", "-V", "none", "-r", "/dev/null", "-d", folder, "--dry-run", *more], stdin=f, capture_output=True, text=True, errors="replace")
        said = done.stdout + done.stderr
        if done.returncode == 0:
            if "-R" not in more:
                with open(full) as f:
                    subprocess.run(["patch", "-p" + strip, "-f", "-V", "none", "-r", "/dev/null", "-d", folder, *more], stdin=f, capture_output=True, check=True)
            return None
        if last is None or "Hunk #" in said and "Hunk #" not in last:
            last = said
    target, reason = "", []
    for row in last.splitlines():
        m = re.match(r"patching file '?(.+?)'?(?: using .*)?$", row, re.I)
        target = m[1] if m else target
        m = re.match(r"Hunk #(\d+) failed at (\d+)", row, re.I)
        if m:
            reason.append(f"{target}:{m[2]} is no longer as the patch expects")
    return "; ".join(reason[:4]) or "it changes a file the base does not have, or is no patch: " + " ".join(re.findall(r"^\|?\+\+\+ (\S+)", last, re.M))[:200]


def lay(copy, name, card, done, chain=()):
    if name in done:
        return
    if name in chain:
        raise No("these slips need each other: " + " ".join(chain + (name,)))
    for other in card["needs"]:
        if state(other)[0] in ("BUILT", "SEEN"):
            continue
        try:
            lay(copy, other, slip(other), done, chain + (name,))
        except No as e:
            raise No(f"needs {other}: {e}")
    inside = True
    for path, full, mark in card["items"]:
        if path.endswith((".patch", ".diff")):
            with open(full, errors="replace") as f:
                for row in f:
                    m = re.match(r"(?:---|\+\+\+) (?:[ab]/)?((?:Tests|Tools|Build|Assets)/\S+)", row)
                    if m and ".." not in m[1] and os.path.isfile(os.path.join(ROOT, m[1])) and not os.path.exists(os.path.join(copy, m[1])):
                        os.makedirs(os.path.dirname(os.path.join(copy, m[1])), exist_ok=True)
                        shutil.copy(os.path.join(ROOT, m[1]), os.path.join(copy, m[1]))
            if patch(copy, full, "-R") is None:
                continue
            bad = patch(copy, full)
            if bad:
                raise No(f"{os.path.basename(path)}: {bad}")
            inside = False
        elif path.endswith(".swift"):
            there = os.path.join(copy, "Sources", os.path.basename(path))
            if not os.path.exists(there) or md5(there) != mark:
                shutil.copy(full, there)
                inside = False
    book = os.path.join(copy, "Sources", "PartCatalog.swift")
    for part, *needs in card["parts"]:
        for f in [part + "Part", *needs]:
            if not os.path.exists(os.path.join(copy, "Sources", f + ".swift")):
                raise No(f"part {part} lacks {f}.swift")
        with open(book) as f:
            text = f.read()
        if f'("{part}", ' not in text:
            head, close, tail = text.rpartition("    ]\n")
            with open(book, "w") as f:
                f.write(f'{head}        ("{part}", {part}Part.self),\n{close}{tail}')
            inside = False
    done[name] = inside


def check(copy):
    run = subprocess.Popen([os.path.join(ROOT, "Tools", "check.sh"), "--from", os.path.join(copy, "Sources"), "--strict"], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace", start_new_session=True)
    JOBS.add(run)
    try:
        said = run.communicate()[0]
    finally:
        JOBS.discard(run)
    if run.returncode:
        found = re.findall(r"^\w+\.swift:\d+:\d+: error: .*", said, re.M)
        raise No((found[0][:220] + (f" (and {len(found) - 1} more)" if len(found) > 1 else "")) if found else "strict check: " + " ".join(said.split())[-250:])
    lost = re.findall(r"^added because it is needed.*?: (.*)", said, re.M)
    if lost:
        raise No("uses files that neither the slip nor the base has: " + " ".join(re.sub(r" [0-9a-f]{8}\b", "", " ".join(lost)).split()))


JOBS = set()


def copied(home):
    copy = tempfile.mkdtemp(prefix="vesper-ready.", dir="/private/tmp")
    os.makedirs(os.path.join(copy, "Sources"))
    subprocess.run(["cp", "-c", *[os.path.join(home, n) for n in os.listdir(home) if n.endswith(".swift")], os.path.join(copy, "Sources")], check=True)
    return copy


def family(name, card, seen=None):
    seen = {} if seen is None else seen
    if name not in seen:
        seen[name] = [m for _, _, m in card["items"]] + [str(card["parts"])]
        for other in card["needs"]:
            family(other, slip(other), seen)
    return seen


def attempt(name, home, label, again):
    was, start, card, digest = state(name), time.time(), None, ""
    if was[0] in ("BUILT", "SEEN"):
        return was[0], was[1], was[3], was
    copy = None
    try:
        card = slip(name)
        digest = hashlib.md5(repr(sorted(family(name, card).items())).encode()).hexdigest()[:12]
        if not again and was[0] in ("FITS", "NO") and was[1] == label and was[2] == digest:
            return was[0], label, was[3] + " (tried before, nothing changed since)", was
        copy, done = copied(home), {}
        lay(copy, name, card, done)
        note = "" if card["base"].removeprefix("src-") == label else f"made for {card['base']}"
        if done[name]:
            loose = [p for p, _, _ in card["items"] if not p.endswith((".swift", ".patch", ".diff"))]
            if loose and len(loose) == len(card["items"]):
                word, why = "FITS", "only files that are no code: they are there and have the right md5"
            else:
                word, why = "BUILT", f"already in {label}"
        else:
            check(copy)
            loose = [p for p, _, _ in card["items"] if not p.endswith((".swift", ".patch", ".diff"))]
            word, why = "FITS", "; ".join(x for x in (note, "not tried, only their md5: " + " ".join(loose) if loose else "", f"{time.time() - start:.0f} s") if x)
    except No as e:
        word, why = "NO", str(e)
    finally:
        if copy:
            shutil.rmtree(copy, ignore_errors=True)
    write(name, word, label, digest, why, time.strftime("%d %b %H:%M"))
    if word != "NO" and card:
        for old in card["replaces"]:
            if state(old)[0] not in ("BUILT", "SEEN", "REPLACED") and os.path.isdir(os.path.join(READY, old)):
                write(old, "REPLACED", label, "", "by " + name, time.strftime("%d %b %H:%M"))
    return word, label, why, was


def together(names, home):
    copy, done, order = copied(home), {}, []
    try:
        for name in names:
            before = copy + ".before"
            subprocess.run(["cp", "-Rc", copy, before], check=True)
            try:
                lay(copy, name, slip(name), done)
                order.append(name)
            except No as e:
                shutil.rmtree(copy)
                os.rename(before, copy)
                done = {k: v for k, v in done.items() if k in order}
                print(f"TOGETHER: {name} does not go in after {' '.join(order)}: {e}", flush=True)
            shutil.rmtree(before, ignore_errors=True)
        if len(order) > 1:
            try:
                check(copy)
                print("TOGETHER FITS: " + " ".join(order))
            except No as e:
                print(f"TOGETHER NO: {' '.join(order)}: {e}")
    finally:
        shutil.rmtree(copy, ignore_errors=True)
        shutil.rmtree(copy + ".before", ignore_errors=True)


def stop(number, _):
    for run in list(JOBS):
        try:
            os.killpg(run.pid, signal.SIGTERM)
        except OSError:
            pass
    sys.exit(128 + number)


def main():
    words = [w for w in sys.argv[1:] if w != "--again"]
    again = "--again" in sys.argv
    if len(words) != 1 or words[0].startswith("-") and words[0] != "--all":
        print(HELP)
        return 64
    for number in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        signal.signal(number, stop)
    home, label = base()
    if words[0] != "--all":
        name = os.path.basename(words[0].rstrip("/"))
        word, label, why, _ = attempt(name, home, label, again)
        print(f"{word} {name} on {label}: {why}")
        return 0 if word != "NO" else 1
    names = sorted(n for n in (os.listdir(READY) if os.path.isdir(READY) else []) if os.path.isfile(os.path.join(READY, n, "slip")) and state(n)[0] not in ("BUILT", "SEEN", "REPLACED"))
    if not names:
        print("no slip is waiting")
        return 0
    turned, fits, code = [], [], 0
    with ThreadPoolExecutor(2) as crew:
        for name, (word, label, why, was) in zip(names, crew.map(lambda n: attempt(n, home, label, again), names)):
            print(f"{word} {name} on {label}: {why}", flush=True)
            if word == "FITS":
                fits.append(name)
            if word == "NO":
                code = 1
                if was[0] != "NO":
                    try:
                        owner = slip(name)["owner"]
                    except No:
                        owner = "owner unknown"
                    turned.append(f"{name} ({owner})")
    fits = [n for n in fits if state(n)[0] != "REPLACED"]
    if len(fits) > 1:
        together(fits, home)
    if turned:
        print("TELL ONLY THESE, their slip turned to NO: " + ", ".join(turned))
    return code


if __name__ == "__main__":
    sys.exit(main())
