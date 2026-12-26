import argparse, ctypes, fcntl, gc, hashlib, marshal, os, re, shlex, shutil, signal, subprocess, sys, tempfile, threading, time, zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
STORE = os.environ.get("VESPER_STORE", os.path.join(ROOT, "Build", "Cache"))
MODULE = "vesper"
TARGET = "arm64-apple-macosx15.0"
FORMAT = "3"
STORE_LIMIT = 2 << 30
MARKS = {"fast": [0, 0, 12, 16, 20], "quick": [0, 0, 12]}
SMALL = 3
KINDS = "tnpmdex"
CHARS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._"
began = time.time()
waited = 0.0


def sha(*parts):
    h = hashlib.sha256()
    for part in parts:
        part = part if isinstance(part, bytes) else str(part).encode()
        h.update(len(part).to_bytes(8, "little"))
        h.update(part)
    return h.hexdigest()[:32]


def put(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    temp = f"{path}.{os.getpid()}.{threading.get_ident()}"
    with open(temp, "wb") as f:
        f.write(data)
    os.replace(temp, path)


def five(data):
    return hashlib.md5(data).hexdigest()


def bitstream(data):
    pos, blocks, out = 32, {}, []
    if data[:4] != b"DEPS":
        raise ValueError("not a dependency file")

    def fixed(width):
        nonlocal pos
        if not width:
            return 0
        byte, shift = pos >> 3, pos & 7
        value = (int.from_bytes(data[byte:byte + ((shift + width + 7) >> 3)], "little") >> shift) & ((1 << width) - 1)
        pos += width
        return value

    def vbr(width):
        value = shift = 0
        high = 1 << (width - 1)
        while True:
            chunk = fixed(width)
            value |= (chunk & (high - 1)) << shift
            if not chunk & high:
                return value
            shift += width - 1

    def align():
        nonlocal pos
        pos = (pos + 31) & ~31

    def scalar(op):
        kind, width = op
        if kind == 0:
            return width
        if kind == 1:
            return fixed(width)
        if kind == 2:
            return vbr(width) if width else 0
        return ord(CHARS[fixed(6)])

    def shape():
        ops = []
        for _ in range(vbr(5)):
            if fixed(1):
                ops.append((0, vbr(8)))
            else:
                kind = fixed(3)
                ops.append((kind, vbr(5) if kind in (1, 2) else 0))
        return ops

    def block(width, number, end):
        nonlocal pos
        shapes, current = list(blocks.get(number, [])), None
        while pos < end:
            code = fixed(width)
            if code == 0:
                align()
                return
            if code == 1:
                inner, wide = vbr(8), vbr(4)
                align()
                size = fixed(32)
                block(wide, inner, pos + size * 32)
            elif code == 2:
                ops = shape()
                (blocks.setdefault(current, []) if number == 0 else shapes).append(ops)
            elif code == 3:
                record = vbr(6)
                values = [vbr(6) for _ in range(vbr(6))]
                if number == 0:
                    current = values[0] if record == 1 else current
                else:
                    out.append((record, values, None))
            else:
                ops, values, blob, i = shapes[code - 4], [], None, 0
                while i < len(ops):
                    if ops[i][0] == 3:
                        values += [scalar(ops[i + 1]) for _ in range(vbr(6))]
                        i += 1
                    elif ops[i][0] == 5:
                        size = vbr(6)
                        align()
                        blob = data[pos >> 3:(pos >> 3) + size]
                        pos += size * 8
                        align()
                    else:
                        values.append(scalar(ops[i]))
                    i += 1
                out.append((values[0], values[1:], blob))

    block(2, -1, len(data) * 8)
    return out


def plain(context):
    return re.sub(r"[VCO](?=\d|$)", "_", context)


def names(data, text):
    expected, heads, near, met = text.name, text.heads, {}, set()

    def head(kind, context, name):
        if kind == 0:
            found = [name] if name in heads else []
            met.update(found)
        elif context in near:
            return near[context]
        else:
            found = [n for n in sorted(heads) if f"{len(n)}{n}" in context]
            met.update(found)
            if re.search(r"(?<!\d)0[A-Za-z]", context):
                found = sorted(heads)
        both = "".join(heads[n] for n in found)
        if kind:
            near[context] = both
        return both

    words, nodes = [""], []
    for record, values, blob in bitstream(data):
        if record == 2:
            nodes.append([values, None])
        elif record == 3:
            nodes[-1][1] = blob.decode()
        elif record == 5:
            words.append(blob.decode())
        elif record not in (1, 4):
            raise ValueError(f"unknown dependency record {record}")
    whole = next(mark for values, mark in nodes if values[0] == 6 and values[1] == 0 and values[4])
    if not any(values[0] == 6 and words[values[3]] == f"src/{expected}.swift" for values, mark in nodes):
        raise ValueError(f"dependency record does not belong to {expected}")
    gives, needs = {}, set()
    for values, mark in nodes:
        kind, aspect, context, name, provided = values[:5]
        if kind > 4:
            continue
        key = f"{KINDS[kind]}{plain(words[context])}\0{words[name]}"
        if provided:
            if aspect == 0:
                mark = mark + head(kind, words[context], words[name]) if mark else whole
                gives[key] = mark if gives.get(key, mark) == mark else sha(*sorted((gives[key], mark)))
            if kind != 4:
                needs.add(key)
        else:
            needs.add(key)
    rest = "".join(heads[n] for n in sorted(heads) if n not in met) + text.look()[2]
    if rest:
        gives = {key: sha(mark, rest) for key, mark in gives.items()}
    return gives, needs


def note(kind, *rest):
    line = "\t".join([f"{time.time():.0f}", kind] + [str(x) for x in rest]) + "\n"
    with open(os.path.join(STORE, "log.tsv"), "a") as f:
        f.write(line)


def still():
    try:
        return time.time() - os.stat(os.path.join(ROOT, "Build", "QUIET")).st_mtime < 60
    except OSError:
        return False


def quiet():
    return not os.environ.get("VESPER_QUIET") and still()


class Running:
    stop, folder = False, None
    jobs, tickets = set(), set()

    @classmethod
    def run(cls, line, folder=None, group=False, output=True, **more):
        pipe = subprocess.PIPE if output else None
        job = subprocess.Popen(line, cwd=folder, stdout=pipe, stderr=pipe, text=True, errors="replace", start_new_session=group, **more)
        cls.jobs.add((job, group))
        try:
            if cls.stop:
                job.terminate()
            out, err = job.communicate()
            return subprocess.CompletedProcess(line, job.returncode, out, err)
        finally:
            cls.jobs.discard((job, group))

    @classmethod
    def end(cls, number, _):
        cls.stop = True
        for job, group in list(cls.jobs):
            try:
                os.killpg(job.pid, signal.SIGTERM) if group else job.terminate()
            except OSError:
                pass
        for path in list(cls.tickets):
            try:
                os.unlink(path)
            except OSError:
                pass
        if cls.folder:
            shutil.rmtree(cls.folder, ignore_errors=True)
        os._exit(128 + number)


def free():
    value, size = ctypes.c_int(0), ctypes.c_size_t(4)
    ctypes.CDLL(None).sysctlbyname(b"kern.memorystatus_level", ctypes.byref(value), ctypes.byref(size), None, 0)
    return value.value


def claim(name):
    held = open(os.path.join(ROOT, "Build", name + ".lock"), "a")
    try:
        fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
        return held
    except OSError:
        held.close()
        return None


def lanes(kind):
    return [(kind + (str(i + 1) if i else ""), mark) for i, mark in enumerate(MARKS[kind])]


class Line:
    def __init__(self, name):
        self.folder = os.path.join(ROOT, "Build", "Queue", name)

    def ahead(self, ticket):
        count = 0
        for other in sorted(os.listdir(self.folder)):
            if other >= ticket:
                break
            path = os.path.join(self.folder, other)
            try:
                fresh = time.time() - os.stat(path).st_mtime < 120
                os.kill(int(other.rsplit(".", 1)[1]), 0)
            except (OSError, ValueError):
                fresh = False
            if fresh:
                count += 1
                continue
            try:
                os.unlink(path)
            except OSError:
                pass
        return count

    def wait(self, ticket, places, fast, tell, pulse=None):
        os.makedirs(self.folder, exist_ok=True)
        path, start, beat, told = os.path.join(self.folder, ticket), time.time(), 0, False
        Running.tickets.add(path)
        try:
            while True:
                if time.time() - beat > 20:
                    beat = time.time()
                    if pulse and pulse():
                        ticket, last = "0" + ticket[1:], path
                        path = os.path.join(self.folder, ticket)
                        Running.tickets.add(path)
                        Running.tickets.discard(last)
                        if os.path.exists(last):
                            os.unlink(last)
                    with open(path, "w"):
                        pass
                still = quiet()
                ahead = self.ahead(ticket)
                if not still and not ahead:
                    room = free()
                    for name, need in places():
                        held = claim(name) if room >= need else None
                        if held:
                            return held
                if not told and time.time() - start > 15:
                    told = True
                    print("waiting for a true timing to finish" if still else tell(ahead), flush=True)
                time.sleep(1 if ahead or still else fast)
        finally:
            Running.tickets.discard(path)
            try:
                os.unlink(path)
            except OSError:
                pass


class Seats:
    def __init__(self):
        self.turn, self.light, self.line, self.early = threading.Lock(), threading.Lock(), Line("fast"), 0
        self.small = Line("light")
        self.watch, self.busy, self.queued, self.since, self.stuck = threading.Lock(), 0, 0, time.time(), 0.0

    def shift(self, busy, queued):
        with self.watch:
            now = time.time()
            if self.queued and not self.busy:
                self.stuck += now - self.since
            self.since, self.busy, self.queued = now, self.busy + busy, self.queued + queued

    def run(self, line, folder, cost, light=False, wanted=None):
        held, first = None, 100000 if os.environ.get("VESPER_FIRST") else 0
        self.shift(0, 1)
        try:
            held = self.seat(cost, light, first)
        finally:
            self.shift(1, -1)
        try:
            if wanted and not wanted():
                return None
            start = time.time()
            done = Running.run(line, folder, pass_fds=[held.fileno()] if held else [])
            done.spent = time.time() - start
            return done
        finally:
            self.shift(-1, 0)
            if held:
                held.close()

    def seat(self, cost, light, first):
        held = None
        if not os.environ.get("VESPER_FREE"):
            if light:
                with self.light:
                    held = self.small.wait(f"{time.time() - first:017.6f}.0.{os.getpid()}", lambda: lanes("quick"), 0.5, lambda n: "waiting for a type check lane")
            else:
                with self.turn:
                    held = self.line.wait(f"{time.time() + min(cost, 90) - (first or self.early):017.6f}.0.{os.getpid()}", lambda: lanes("fast"), 0.25, lambda n: "waiting for a lane")
        return held


SEATS = Seats()


class Tool:
    def __init__(self):
        developer = os.environ.get("DEVELOPER_DIR") or os.path.realpath("/var/db/xcode_select_link")
        front = os.path.join(developer, "Toolchains/XcodeDefault.xctoolchain/usr/bin/swift-frontend")
        stat = os.stat(front)
        me = sha(FORMAT, front, stat.st_mtime_ns, stat.st_size, os.path.realpath(os.path.join(developer, "Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk")), TARGET, MODULE)
        self.id = Text.tool = me
        path = os.path.join(STORE, "tool", me)
        try:
            with open(path, "rb") as f:
                self.compile, self.link = marshal.load(f)
        except (OSError, ValueError, EOFError):
            with tempfile.TemporaryDirectory() as d:
                for n in "ab":
                    open(f"{d}/{n}.swift", "w").close()
                text = subprocess.run(["xcrun", "swiftc", "-swift-version", "5", "-O", "-module-name", MODULE, "-target", TARGET, "a.swift", "b.swift", "-emit-executable", "-o", "out", "-driver-print-jobs"], cwd=d, capture_output=True, text=True, check=True).stdout.splitlines()
            first, last = shlex.split(text[0]), shlex.split(text[-1])
            self.compile = [first[0]] + first[first.index("-target"):first.index("-o")]
            self.link = [last[0]] + last[last.index("-O3"):last.index("-o")]
            put(path, marshal.dumps((self.compile, self.link)))

    def front(self, mode, order, primaries, wide, defines, library):
        flags = [x for x in self.compile[1:] if wide or x != "-O"]
        line = [self.compile[0], "-frontend", mode]
        for n in order:
            line += ["-primary-file", f"src/{n}.swift"] if n in primaries else [f"src/{n}.swift"]
        line += flags + ([] if wide else ["-Onone"])
        for d in defines:
            line += ["-D", d]
        return line + (["-parse-as-library"] if library else [])


DECLARED = re.compile(rb"(?:^|[;}])[ \t]*((?:@\w+(?:\([^)\n]*\))?\s+|[a-z]+(?:\(\w+\))?\s+)*?)(?:struct|class|enum|protocol|actor|typealias|func|let|var)[ \t]+(\w+)", re.M)
HIDDEN = re.compile(rb"^((?:@\w+(?:\([^)\n]*\))?\s+|[a-z]+(?:\(\w+\))?\s+)*?)(?:struct|class|enum|protocol|actor|typealias|func|let|var)[ \t]+(\w+)", re.M)
PRIVATE = re.compile(rb"\b(?:private|fileprivate)\b(?!\()")


TOKENS = re.compile(rb'"""(?:[^\\]|\\.)*?"""|(#+)".*?"\1|"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/|[{}]', re.S)
WORDS = re.compile(rb"\b(?:(struct|class|enum|protocol|actor|extension)\s+(?!(?:func|var|let|subscript|init)\b)`?([A-Za-z_][\w.]*)|(func|init|subscript|deinit|var|let)\b)")


def outline(data):
    outer, crust, heads, stack, piece, at = [], [], {}, [], [], 0
    for m in TOKENS.finditer(data):
        piece.append(data[at:m.start()])
        at = m.end()
        if m[0] == b"{":
            text, piece, kind = b"".join(piece), [], "body"
            if not stack or stack[-1] != "body":
                outer.append(text)
                last = None
                for last in WORDS.finditer(text):
                    pass
                if stack and stack[-1] == "value" or last and last[3] in (b"let", b"var") and b"=" in text[last.end():]:
                    kind = "value"
                elif last and last[1]:
                    kind, start = "type", text.rfind(b"\n", 0, last.start()) + 1
                    while start and text[text.rfind(b"\n", 0, start - 1) + 1:start].lstrip().startswith(b"@"):
                        start = text.rfind(b"\n", 0, start - 1) + 1
                    heads.setdefault(last[2].split(b".")[-1].decode(), []).append(b" ".join(text[start:].split()))
                if "type" not in stack:
                    crust.append(text + b"{")
            stack.append(kind)
        elif m[0] == b"}":
            if not stack:
                return None, None, {}
            if stack.pop() != "body":
                outer.append(b"".join(piece))
                if "type" not in stack and piece:
                    crust.append(b" ".join(piece))
            if "type" not in stack and "body" not in stack:
                crust.append(b"}")
            piece = []
        elif m[0][:2] == b"//" or m[0][:2] == b"/*":
            piece.append(b" ")
        else:
            piece.append(b'""')
    if stack:
        return None, None, {}
    outer.append(b"".join(piece + [data[at:]]))
    crust.append(outer[-1])
    return b" ".join(outer), b"\n" + b"".join(crust), {n: sha(*found)[:12] for n, found in heads.items()}


def study(data):
    outer, crust, heads = outline(data)
    if outer is None:
        return frozenset(), {}, sha(data)[:12]
    if b"private " not in data:
        return frozenset(), heads, ""
    found, public, chunks = {}, set(), re.split(rb"\n(?=[@\w])", crust)
    for chunk in chunks:
        m = HIDDEN.match(chunk)
        if m and PRIVATE.search(m[1]):
            found.setdefault(m[2], []).append(chunk)
        else:
            public.add(chunk)
    for chunk in public if found else []:
        if re.search(rb"\b(?:let|var)\b", chunk.split(b"{")[0]):
            for word in set(re.findall(rb"\w+", chunk)) & found.keys():
                del found[word]
    for m in DECLARED.finditer(data if b"\n#if" in data else b"\n".join(chunks)) if found else []:
        if m[2] in found and not PRIVATE.search(m[1]):
            del found[m[2]]
    used, deep = {}, []
    for word in re.findall(rb"\w+", outer) if found else []:
        if word in found:
            used[word] = used.get(word, 0) + 1
    for name in sorted(found):
        if used.get(name, 0) != len(found[name]):
            deep += [b" ".join(re.sub(rb"\b\d[\d_]*", b"0", chunk).split()) for chunk in found[name]]
    return frozenset(n.decode() for n in found), heads, sha(*deep)[:12] if deep else ""


def slim():
    gc.collect()
    relief = ctypes.CDLL(None).malloc_zone_pressure_relief
    relief.argtypes, relief.restype = (ctypes.c_void_p, ctypes.c_size_t), ctypes.c_size_t
    relief(None, 0)


def lines(items):
    items = list(items)
    data = "\n".join(items).encode()
    if data.count(b"\n") != max(0, len(items) - 1):
        raise ValueError("a name with a line break")
    return data


class Table(dict):
    def __init__(self):
        self.flat, self.seen = None, {}


class Text:
    tool = ""

    def __init__(self, name, data, own, defines):
        self.name, self.data, self.own, self.born = name, data, own, None
        self.library = name != "main" and re.search(rb"^\s*@main\b", data, re.M) is not None
        words = set()
        for line in re.findall(rb"^\s*#(?:else)?if\b(.*)$", data, re.M):
            words |= set(re.findall(rb"\w+", line))
        self.defines = [d for d in defines if d.encode() in words]
        self.key = sha(Text.tool, name, data, *self.defines)
        self.known = None

    def look(self):
        if self.known is None:
            path = os.path.join(STORE, "outline", self.key[:2], self.key)
            try:
                with open(path, "rb") as f:
                    self.known = marshal.load(f)
            except (OSError, ValueError, EOFError):
                self.known = study(self.data)
                put(path, marshal.dumps(self.known))
        return self.known

    @property
    def hidden(self):
        return self.look()[0]

    @property
    def heads(self):
        return self.look()[1]


class Work:
    def __init__(self, texts, tool, wide, defines):
        self.tool, self.wide, self.defines = tool, wide, defines
        self.dir = Running.folder = os.path.join(STORE, "work", f"{os.getpid()}")
        self.texts, self.gives, self.left, self.spent = {}, {}, 0.0, {}
        self.stats = {"checked": 0, "compiled": 0}
        self.lock = threading.Lock()
        for t in texts:
            self.texts[t.name] = t

    def interface(self, text):
        if text.key not in self.gives:
            try:
                with open(os.path.join(STORE, "gives", text.key[:2], text.key), "rb") as f:
                    self.gives[text.key] = marshal.load(f)
            except (OSError, ValueError, EOFError):
                return None
        return self.gives[text.key]

    def learn(self, text, gives):
        self.gives[text.key] = gives
        put(os.path.join(STORE, "gives", text.key[:2], text.key), marshal.dumps(gives))

    def tag(self, slot, entry, needs=None, seen=None):
        if needs is None:
            try:
                with open(os.path.join(slot, entry), "rb") as f:
                    old = marshal.load(f)
            except (OSError, ValueError, EOFError):
                return None
            needs, seen = old["needs"], old["seen"]
        data = lines(sorted(needs))
        need = sha(data)
        path = os.path.join(STORE, "needs", need[:2], need)
        if not os.path.exists(path):
            put(path, zlib.compress(data, 1))
        mark = self.digest(seen)
        put(os.path.join(slot, f"k.{need}.{mark}.{entry}"), b"")
        return need, mark

    def digest(self, seen):
        return sha(lines(f"{key}\2{mark}" for key, mark in sorted(seen.items())))

    def sight(self, slot, name, need, entries, table):
        if (name, need) not in table.seen:
            path = os.path.join(STORE, "needs", need[:2], need)
            for turn in range(2):
                try:
                    with open(path, "rb") as f:
                        data = zlib.decompress(f.read())
                    if time.time() - os.stat(path).st_mtime > 1800:
                        os.utime(path)
                    break
                except (OSError, zlib.error):
                    if turn or not any(self.tag(slot, entry) for entry in entries):
                        return None
            table.seen[name, need] = self.digest(self.view(name, set(data.decode().split("\n")), table))
        return table.seen[name, need]

    def table(self):
        table = Table()
        for name, text in self.texts.items():
            mode = "s" if name == "main" else ""
            for key, mark in (self.interface(text) or {}).items():
                if key[:2] != "t\0" or key[2:] not in text.hidden:
                    table.setdefault(key, []).append((name, f"{name}:{mode}{mark}"))
        return table

    def view(self, name, needs, table):
        if table.flat is None:
            table.flat = {key: (rows[0][0], rows[0][1]) if len(rows) == 1 else (None, rows) for key, rows in table.items()}
        flat = table.flat
        seen = {}
        for key in needs & flat.keys():
            owner, mark = flat[key]
            if owner is None:
                marks = sorted(m for other, m in mark if other != name)
                if marks:
                    seen[key] = "+".join(marks)
            elif owner != name:
                seen[key] = mark
        return seen

    def match(self, kind, text, table):
        if kind != "O":
            better = self.match("O", text, table)
            if better:
                return better
        slot = os.path.join(STORE, kind, text.key[:2], text.key)
        try:
            found = set(os.listdir(slot))
        except OSError:
            return None
        entries, tags = {n for n in found if "." not in n}, {}
        for n in found:
            if n.startswith("k.") and n.count(".") == 3:
                _, need, mark, entry = n.split(".")
                if entry in entries:
                    tags.setdefault(need, {})[mark] = entry
        for entry in entries - {e for marks in tags.values() for e in marks.values()}:
            made = self.tag(slot, entry)
            if made:
                tags.setdefault(made[0], {}).setdefault(made[1], entry)
        for need, marks in tags.items():
            entry = marks.get(self.sight(slot, text.name, need, marks.values(), table))
            if entry and (kind == "check" or entry + ".o" in found):
                return os.path.join(slot, entry)
        return None

    def sources(self):
        src = os.path.join(self.dir, "src")
        shutil.rmtree(src, ignore_errors=True)
        os.makedirs(src)
        for t in self.texts.values():
            with open(os.path.join(src, t.name + ".swift"), "wb") as f:
                f.write(t.data)

    def swift(self, mode, primaries, extra, cost, rank, wanted=None):
        library = any(self.texts[n].library for n in primaries)
        line = self.tool.front(mode, sorted(self.texts), primaries, self.wide, self.defines, library) + extra
        for turn in range(2):
            done = SEATS.run(line, self.dir, cost, mode == "-typecheck", wanted)
            if done is None:
                return None
            self.spent[threading.get_ident()] = done.spent
            errors = {(m[1], m[2], m[3]) for m in re.finditer(r"^src/(.+?)\.swift:(\d+:\d+): error: (.*)", done.stderr, re.M)}
            if not done.returncode or errors:
                return done.returncode, errors
        errors = {(primaries[0], "0:0", f"compiler exit {done.returncode}, twice: " + done.stderr[-1500:])}
        if -done.returncode in (signal.SIGABRT, signal.SIGSEGV, signal.SIGILL, signal.SIGTRAP, signal.SIGBUS):
            return done.returncode, errors
        raise Broken({primaries[0]: errors})

    def interfaces(self, unknown):
        self.sources()
        wanted, errors = sorted(unknown), {}
        while wanted:
            paths = {n: os.path.join(self.dir, n + ".gives") for n in wanted}
            extra = ["-experimental-skip-all-function-bodies"]
            for n in wanted:
                extra += ["-emit-reference-dependencies-path", paths[n]]
            code, found = self.swift("-typecheck", wanted, extra, 2, 0)
            if code == 0:
                for n in wanted:
                    with open(paths[n], "rb") as f:
                        self.learn(self.texts[n], names(f.read(), self.texts[n])[0])
                break
            for e in found:
                errors.setdefault(e[0], set()).add(e)
            rest = [n for n in wanted if n not in errors]
            if len(rest) == len(wanted):
                break
            wanted = rest
        return errors

    def run(self, kind, text, rank, wanted):
        deps, obj = os.path.join(self.dir, f"{text.name}.{kind}.deps"), os.path.join(self.dir, f"{text.name}.o")
        extra = ["-emit-reference-dependencies-path", deps] + ([] if kind == "check" else ["-o", obj])
        done = self.swift("-typecheck" if kind == "check" else "-c", [text.name], extra, self.left, rank, wanted)
        if done is None:
            return None
        with self.lock:
            self.stats["checked" if kind == "check" else "compiled"] += 1
        if done[0]:
            return done[1]
        with open(deps, "rb") as f:
            gives, needs = names(f.read(), text)
        put(os.path.join(STORE, "cost", f"{kind}-{text.name}"), str(self.spent[threading.get_ident()]).encode())
        note("file", kind, text.name, f"{self.spent[threading.get_ident()]:.1f}", text.key[:8], os.getpid())
        return gives, needs, obj

    def together(self, group, rank):
        group = sorted(group)
        paths = {n: os.path.join(self.dir, f"{n}.check.deps") for n in group}
        extra = []
        for n in group:
            extra += ["-emit-reference-dependencies-path", paths[n]]
        done = self.swift("-typecheck", group, extra, self.left, rank)
        if done[0]:
            return False
        with self.lock:
            self.stats["checked"] += len(group)
        found = {}
        for n in group:
            with open(paths[n], "rb") as f:
                found[n] = names(f.read(), self.texts[n])
        every = set().union(*[needs for _, needs in found.values()])
        return {n: (gives, every) for n, (gives, _) in found.items()}

    def save(self, kind, text, needs, table, obj):
        with open(os.path.join(self.dir, "src", text.name + ".swift"), "rb") as f:
            data = f.read()
        if data != text.data:
            raise Broken({text.name: {(text.name, "0:0", "the compiler was given another text than the one asked for; run the build again")}})
        seen = self.view(text.name, needs, table)
        slot = os.path.join(STORE, kind, text.key[:2], text.key)
        os.makedirs(slot, exist_ok=True)
        path = os.path.join(slot, sha(marshal.dumps(sorted(seen.items())), marshal.dumps(sorted(needs))))
        if kind != "check":
            os.replace(obj, path + ".o")
        put(path, marshal.dumps({"needs": needs, "seen": seen}))
        self.tag(slot, os.path.basename(path), needs, seen)
        put(os.path.join(slot, "m." + five(data)), b"")
        return path

    def close(self):
        shutil.rmtree(self.dir, ignore_errors=True)


class Busy:
    def __init__(self, kind, text):
        path = os.path.join(STORE, "busy", f"{kind}-{text.key}")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        self.file = open(path, "w")

    def take(self, wait):
        try:
            fcntl.flock(self.file, fcntl.LOCK_EX | (0 if wait and not os.environ.get("VESPER_FREE") and not os.environ.get("VESPER_FIRST") else fcntl.LOCK_NB))
            return True
        except OSError:
            return bool(wait)

    def free(self):
        self.file.close()


class Broken(Exception):
    pass


class Ready(Exception):
    pass


class Build:
    def __init__(self, texts, parts, tool, wide, defines, kind, swap):
        self.parts = parts or {}
        self.work = Work(texts, tool, wide, defines)
        self.kind, self.swap, self.tried, self.replaced = kind, swap, {}, {}
        self.workers = int(os.environ.get("VESPER_JOBS", "4"))
        self.green = self.ship = self.fresh = False
        self.left = {}
        self.gate = None
        self.notes = {}
        self.spare = []

    @property
    def texts(self):
        return self.work.texts

    def cost(self, name):
        try:
            with open(os.path.join(STORE, "cost", f"{self.kind}-{name}")) as f:
                return float(f.read())
        except (OSError, ValueError):
            return len(self.texts[name].data) / (60000 if self.kind == "check" else 7000)

    def unknown(self):
        return [n for n, t in self.texts.items() if self.work.interface(t) is None]

    def survey(self):
        table = self.work.table()
        hits = {n: self.work.match(self.kind, t, table) for n, t in self.texts.items()}
        return table, {n: p for n, p in hits.items() if p}, [n for n, p in hits.items() if not p]

    def crew(self, tasks, action):
        tasks, lock, failures = list(tasks), threading.Lock(), []
        weigh = lambda t: sum(self.cost(n) for n in t) if isinstance(t, list) else self.cost(t)
        self.work.left = sum(weigh(t) for t in tasks)

        def loop(rank):
            while True:
                with lock:
                    if not tasks or failures:
                        return
                    task = tasks.pop(0)
                try:
                    action(task, rank)
                except Exception as e:
                    failures.append(e)
                    return
                with lock:
                    self.work.left = max(1, self.work.left - weigh(task))

        threads = [threading.Thread(target=loop, args=(i,), daemon=True) for i in range(min(self.workers, len(tasks)))]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        if failures:
            raise failures[0]

    def mark(self, table):
        return sha(marshal.dumps([(k, table[k]) for k in sorted(table)]), self.kind)

    def failure(self, name, mark):
        try:
            with open(os.path.join(STORE, "failed", sha(self.texts[name].key, mark)), "rb") as f:
                return {tuple(e) for e in marshal.load(f)}
        except (OSError, ValueError, EOFError):
            return None

    def make(self, stale, table, whole):
        later, errors, lock, moved = [], {}, threading.Lock(), []
        self.work.sources()
        mark = self.mark(table)

        def fail(found):
            with lock:
                for e in found:
                    errors.setdefault(e[0], set()).add(e)

        def go(name, rank, wait=False):
            if isinstance(name, list):
                found = self.work.together(name, rank)
                for n in name if found is False else []:
                    go(n, rank)
                for n, (gives, needs) in (found or {}).items():
                    if whole and gives == self.work.interface(self.texts[n]):
                        self.work.save("check", self.texts[n], needs, table, None)
                    elif gives != self.work.interface(self.texts[n]):
                        self.work.learn(self.texts[n], gives)
                return True
            text = self.texts[name]
            if errors and self.kind != "check":
                return True
            busy, alone = Busy(self.kind, text), wait and bool(os.environ.get("VESPER_FREE") or os.environ.get("VESPER_FIRST"))
            try:
                if wait and not alone:
                    busy.take(True)
                    busy.free()
                    busy = Busy(self.kind, text)
                if self.work.match(self.kind, text, table):
                    return True
                known = self.failure(name, mark)
                if known:
                    fail(known)
                    return True
                done = self.work.run(self.kind, text, rank, lambda: (busy.take(False) or alone) and not self.work.match(self.kind, text, table))
                if done is None:
                    with lock:
                        later.append(name)
                    return True
                if isinstance(done, set):
                    fail(done)
                    if whole and all(e[0] == name and e[1] != "0:0" for e in done):
                        put(os.path.join(STORE, "failed", sha(text.key, mark)), marshal.dumps(sorted(done)))
                    return True
                gives, needs, obj = done
                if gives != self.work.interface(text):
                    with lock:
                        self.work.learn(text, gives)
                        moved.append(name)
                    return True
                if whole:
                    self.work.save(self.kind, text, needs, table, obj)
                return True
            finally:
                busy.free()

        order = sorted(stale, key=lambda n: (not self.texts[n].own, -self.cost(n)))
        if self.kind == "check":
            small = [n for n in order if self.cost(n) < 1.2 and not self.texts[n].library and self.failure(n, mark) is None]
            order = [n for n in order if n not in small] + [small[i::max(1, len(small) // 10)] for i in range(max(1, len(small) // 10)) if small]
        self.crew(order, go)
        while later:
            again, later[:] = list(later), []
            self.crew(again, lambda n, rank: go(n, rank, True))
        return errors

    def glance(self, stale, table):
        kind, self.kind = self.kind, "check"
        try:
            loose = [n for n in self.survey()[2] if n in stale]
            return self.make(loose, table, True) if loose else {}
        finally:
            self.kind = kind

    def settle(self):
        for _ in range(30):
            unknown = self.unknown()
            if unknown:
                errors = self.work.interfaces(unknown)
                if errors:
                    self.notes.update({n: e for n, e in errors.items() if n not in self.notes})
                    if self.mend(errors):
                        continue
                    if self.swap or self.kind != "check":
                        raise Broken(errors)
                    for n in errors:
                        if n in self.texts and self.work.interface(self.texts[n]) is None:
                            for path in (os.path.join(STORE, "good", n + ".swift"), os.path.join(ROOT, "Build", "Good", n + ".swift")):
                                try:
                                    other = read(path, n, False, self.work.defines)
                                except OSError:
                                    continue
                                if self.work.interface(other) is not None:
                                    self.texts[n] = other
                                    break
                            else:
                                del self.texts[n]
                    continue
            whole = not self.unknown()
            table, hits, stale = self.survey()
            if self.gate and self.gate.name == "small" and self.kind != "check" and self.work.stats["compiled"] + len(stale) > SMALL:
                print(f"{len(stale)} files to compile: moving to the line for big builds", flush=True)
                self.gate.enter("door")
                continue
            if not stale:
                if self.notes and not self.swap:
                    raise Broken(self.notes)
                return hits
            early = self.gate and not self.gate.held
            if not early or len(stale) > 2:
                print(f"{'checking' if early or self.kind == 'check' else 'compiling'} {len(stale)}: " + " ".join(sorted(stale)), flush=True)
            if whole and self.kind != "check" and len(stale) > 2 and not self.fresh:
                errors = self.glance(stale, table)
                if errors:
                    if self.mend(errors):
                        continue
                    raise Broken(errors)
                if self.work.table() != table:
                    continue
            if early:
                raise Ready(len(stale))
            errors = self.make(stale, table, whole)
            if errors:
                if self.mend(errors):
                    continue
                raise Broken(errors if self.swap else {**self.notes, **errors})
            if not whole:
                raise Broken(self.notes)
        raise Broken({"main": {("main", "0:0", "the build did not settle; run it again")}})

    def fetch(self, errors):
        lost = {m for group in errors.values() for e in group for m in re.findall(r"cannot find (?:type |operator )?'(\w+)' in scope", e[2])}
        added = False
        shared, known = os.path.join(ROOT, "Sources"), {}
        for folder in [*self.spare, shared] if lost else []:
            for path in os.listdir(folder):
                known.setdefault(path, folder)
        for path, folder in sorted(known.items()):
            name = path[:-6]
            if not path.endswith(".swift") or name in self.texts or name == "main":
                continue
            text = read(os.path.join(folder, path), name, False, self.work.defines)
            if shrunk(name, len(text.data)):
                continue
            if name == "PartCatalog":
                text = Text(name, catalog([n for n, files in app_parts().items() if all(f in self.texts for f in files)]), False, self.work.defines)
            elif folder == shared:
                text.born = time.time()
            made = {m.decode() for m in re.findall(rb"^(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:final|public|internal|open|indirect)\s+)*(?:struct|class|enum|protocol|actor|typealias|func|let|var)\s+(\w+)", text.data, re.M)}
            if lost & made:
                self.texts[name] = text
                self.replaced[name] = "added because it is needed" + (f", from {folder}" if folder != shared else f", from Sources ({' and '.join(self.spare)} has no such file)" if self.spare else "")
                added = True
        return added

    def lay(self):
        if "PartCatalog" in self.texts and not self.texts["PartCatalog"].own:
            self.texts["PartCatalog"] = Text("PartCatalog", catalog(self.parts), False, self.work.defines)

    def leave(self, part, errors):
        book = self.texts.get("PartCatalog")
        if book and book.own and re.search(rb"\b" + part.encode() + rb"Part\b", book.data):
            return False
        files = self.parts.pop(part)
        kept = {f for other in self.parts.values() for f in other} | set(app_list())
        for f in files:
            if f in self.texts and f not in kept and not self.texts[f].own:
                del self.texts[f]
        self.lay()
        self.left[part] = files
        name, place, text = flat(errors)[0]
        self.replaced[part] = f"leaving out part that does not compile ({name}.swift:{place}: {text[:160]})"
        return True

    def together(self, part):
        base, files = read_green(), self.parts[part]
        if self.ship or part + "Part" not in base or any(self.texts[f].own for f in files if f in self.texts):
            return False
        shared = {f for p, other in self.parts.items() if p != part for f in other} | set(app_list())
        for group in ([f for f in files if f not in shared], files if self.fresh else []):
            older = {f: Text(f, base[f], False, self.work.defines) for f in group if f in base}
            moved = {f: t for f, t in older.items() if f not in self.texts or self.texts[f].key != t.key}
            if moved:
                self.texts.update(moved)
                self.replaced.update({f: "using the last good set of its part" for f in moved})
                return True
        return False

    def mend(self, errors):
        if self.fetch(errors):
            return True
        if not self.swap:
            return False
        changed = False
        for name in errors:
            text = self.texts.get(name)
            if text is None or text.own:
                continue
            if name == "PartCatalog":
                rows = list(self.parts)
                for e in flat({name: errors[name]}):
                    row, found = int(e[1].split(":")[0]) - 3, [p for p in rows if f"'{p}Part'" in e[2]]
                    part = found[0] if found else rows[row] if 0 <= row < len(rows) else None
                    if part in self.parts:
                        if any(self.texts[f].own for f in self.parts[part] if f in self.texts):
                            return False
                        changed = self.leave(part, {name: {e}}) or changed
                continue
            tried = self.tried.setdefault(name, {text.key})
            for path in [os.path.join(ROOT, "Build", "Good", name + ".swift")] if self.ship else [os.path.join(STORE, "good", name + ".swift"), os.path.join(ROOT, "Build", "Good", name + ".swift")]:
                try:
                    with open(path, "rb") as f:
                        other = Text(name, f.read(), False, self.work.defines)
                except OSError:
                    continue
                if other.key in tried:
                    continue
                tried.add(other.key)
                self.texts[name] = other
                self.replaced[name] = "using last good"
                changed = True
                break
            else:
                for part in [p for p, files in self.parts.items() if name in files and p + "Part" in self.texts]:
                    changed = self.together(part) or self.leave(part, {name: errors[name]}) or changed
        if changed or self.green or self.ship:
            return changed
        self.green = True
        green = read_green()
        if not green:
            return False
        before, old, kept = dict(self.texts), self.work.table(), (dict(self.parts), dict(self.left), dict(self.replaced))
        for part, files in list(self.left.items()):
            if all(f in green or f in self.texts for f in files):
                for f in files:
                    self.texts.setdefault(f, Text(f, green[f], False, self.work.defines) if f in green else None)
                self.parts[part] = self.left.pop(part)
                self.replaced.pop(part, None)
        self.lay()
        for name, text in before.items():
            if not text.own and name in green and name != "PartCatalog":
                self.texts[name] = Text(name, green[name], False, self.work.defines)
        moved = [n for n in before if self.texts[n].key != before[n].key]
        if moved and all(n in before and before[n].own for n in errors):
            new = self.work.table()
            words = set()
            for n in errors:
                words |= set(re.findall(r"\w+", before[n].data.decode(errors="replace")))
            changed = {k.split("\0")[1] or k for k in old.keys() | new.keys() if k[0] != "d" and sorted(old.get(k, [])) != sorted(new.get(k, []))}
            if not any(w in words or not w.isidentifier() for w in changed):
                moved = []
        if not moved:
            self.work.texts = before
            self.parts, self.left, self.replaced = kept
            return False
        for name in moved:
            if name != "PartCatalog":
                self.replaced[name] = "using last good build"
        return True


def flat(errors):
    return sorted({e for group in errors.values() for e in group}, key=lambda e: (e[0], [int(x) for x in e[1].split(":")]))


def show(errors, limit=40):
    found = flat(errors)
    for name, place, text in found[:limit]:
        print(f"{name}.swift:{place}: error: {text}")
    if len(found) > limit:
        print(f"and {len(found) - limit} more")


def tidy():
    work = os.path.join(STORE, "work")
    for n in os.listdir(work) if os.path.isdir(work) else []:
        try:
            os.kill(int(n), 0)
        except (OSError, ValueError):
            shutil.rmtree(os.path.join(work, n), ignore_errors=True)
    for n in os.listdir(STORE):
        path = os.path.join(STORE, n)
        if n.startswith("whole.") and time.time() - os.stat(path).st_mtime > 7200:
            shutil.rmtree(path, ignore_errors=True)
    stamp = os.path.join(STORE, "tidied")
    try:
        if time.time() - os.stat(stamp).st_mtime < 900:
            return
    except OSError:
        pass
    put(stamp, b"")
    files, total, now = [], 0, time.time()
    places = os.path.join(STORE, "place")
    for n in os.listdir(places) if os.path.isdir(places) else []:
        try:
            if now - os.stat(os.path.join(places, n)).st_mtime > 7200:
                os.unlink(os.path.join(places, n))
        except OSError:
            pass
    for base in ("O", "Onone", "check", "needs", "whole", "busy", "gives", "failed", "outline"):
        for d, _, found in os.walk(os.path.join(STORE, base)):
            for n in found:
                path = os.path.join(d, n)
                try:
                    if n.startswith("k.") and n.count(".") == 3:
                        if n.rsplit(".", 1)[1] not in found:
                            os.unlink(path)
                        continue
                    s = os.stat(path)
                except OSError:
                    continue
                files.append((s.st_mtime, s.st_size, path))
                total += s.st_size
    files.sort()
    for when, size, path in files:
        old = now - when
        if old < 3600 or (total < STORE_LIMIT and old < 86400):
            break
        try:
            os.unlink(path)
        except OSError:
            pass
        total -= size


def app_list():
    with open(os.path.join(ROOT, "Tools", "integrate.sh")) as f:
        found = re.search(r'^for f in (.*) "\$@"; do cp', f.read(), re.M)
    return found[1].split() + ["Bedrock", "Ways", "Routes", "Warmup", "Groundwork"]


def trial():
    link = os.path.join(ROOT, "Build", "Keep", "current")
    folder = os.path.realpath(link)
    return folder if os.path.islink(link) and os.path.isfile(os.path.join(folder, "main.swift")) else None


def trial_name():
    return os.path.basename(trial() or "").removeprefix("src-")


def rows_in(path):
    parts = {}
    try:
        with open(path) as f:
            for line in f:
                words = line.split()
                if words and not words[0].startswith("#"):
                    parts[words[0]] = [words[0] + "Part"] + words[1:]
    except OSError:
        pass
    return parts


def app_parts():
    shared, kept = rows_in(os.path.join(ROOT, "Build", "Parts.txt")), trial()
    if not kept:
        return shared
    own = rows_in(os.path.join(ROOT, "Build", "Keep", f"parts-{trial_name()}.txt"))
    try:
        with open(os.path.join(kept, "PartCatalog.swift"), "rb") as f:
            names = [n.decode() for n in re.findall(rb'\("(\w+)", \w+\.self\)', f.read())]
    except OSError:
        names = []
    return {**{n: own.get(n) or shared.get(n) or [n + "Part"] for n in names}, **{n: files for n, files in shared.items() if n not in names}}


def catalog(parts):
    rows = "".join(f'        ("{n}", {n}Part.self),\n' for n in parts)
    return f"enum PartCatalog {{\n    static let all: [(name: String, type: ScenePart.Type)] = [\n{rows}    ]\n}}\n".encode()


def read(path, name, own, defines):
    with open(path, "rb") as f:
        return Text(name, f.read(), own, defines)


def read_green():
    kept = trial()
    if kept:
        out = {}
        for n in sorted(os.listdir(kept)):
            if n.endswith(".swift"):
                with open(os.path.join(kept, n), "rb") as f:
                    out[n[:-6]] = f.read()
        return out
    try:
        with open(os.path.join(STORE, "base"), "rb") as f:
            return marshal.load(f)
    except (OSError, ValueError, EOFError):
        return {}


def stamp():
    try:
        return os.stat(os.path.join(STORE, "base")).st_mtime_ns
    except OSError:
        return 0


def age(name):
    try:
        return time.time() - os.stat(os.path.join(STORE, name)).st_mtime
    except OSError:
        return 1e9


def old():
    return min(age("fresh"), 1e9) if os.path.exists(os.path.join(STORE, "fresh")) else age("base")


def shrunk(name, size):
    if size >= 120:
        return None
    try:
        with open(os.path.join(ROOT, "Build", "Small.txt")) as f:
            if name in f.read().split():
                return None
    except OSError:
        pass
    history = os.path.join(ROOT, "Build", "History")
    try:
        kept = sorted((d for d in os.listdir(history) if d.startswith("2")), reverse=True)[:30]
    except OSError:
        return None
    for d in kept:
        path = os.path.join(history, d, "Sources", name + ".swift")
        try:
            if os.stat(path).st_size > 1000:
                return path
        except OSError:
            pass
    return None


def fresher(name, data, kept):
    try:
        path = os.path.join(ROOT, "Sources", name + ".swift")
        if os.stat(path).st_mtime <= os.stat(os.path.join(kept, "main.swift")).st_mtime:
            return False
        with open(path, "rb") as f:
            return f.read() != data
    except OSError:
        return False


def guard(a, texts):
    bad, twins = {}, {}
    for name in texts:
        other = twins.setdefault(name.lower(), name)
        if other != name:
            sys.exit(f"NOT BUILT: {other}.swift and {name}.swift are the same file name on this disk. Give one of them another name")
    for name, text in texts.items():
        if text.born is not None or a.source or os.path.realpath(a.places.get(name, "")) == os.path.realpath(os.path.join(ROOT, "Sources", name + ".swift")):
            path = shrunk(name, len(text.data))
            if path:
                bad[name] = path
    if bad:
        aside(a, os.path.join(os.path.abspath(a.folder), a.name))
        sys.exit("NOT BUILT: these files in Sources shrank to almost nothing, somebody overwrote them by mistake. Tell the coordinator; if it is meant, put the name into Build/Small.txt\n" + "\n".join(f"  {n}.swift, last whole copy: {p}" for n, p in sorted(bad.items())))
    had, now = rows(read_green()), app_parts().keys()
    if a.list is None and not a.everything and len(had) > 3 and len(had & now) * 2 < len(had):
        aside(a, os.path.join(os.path.abspath(a.folder), a.name))
        sys.exit(f"NOT BUILT: Build/Parts.txt names only {len(had & now)} of the {len(had)} parts of the last good app, somebody overwrote it by mistake. Tell the coordinator; copies are in Build/History")


def rows(texts):
    book = texts.get("PartCatalog", b"")
    return {n.decode() for n in re.findall(rb'\("(\w+)", \w+\.self\)', book)}


def helpers():
    tool = os.path.join(ROOT, "Tools", "helpers.py")
    if age("helped") < 600 or still() or os.environ.get("VESPER_STORE") or not os.path.exists(tool):
        return
    put(os.path.join(STORE, "helped"), b"")
    subprocess.Popen([sys.executable, tool, "--stop"], cwd=ROOT, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


def warm():
    try:
        with open(os.path.join(STORE, "home")) as f:
            return f.read() == (trial() or "")
    except OSError:
        return not trial()


def refresh():
    if min(old(), age("refreshed")) < 300 and warm() or os.environ.get("VESPER_STORE"):
        return
    clean = {k: v for k, v in os.environ.items() if not k.startswith("VESPER_") and k != "QUICK"}
    with open(os.path.join(STORE, "refresh.log"), "ab") as log:
        subprocess.Popen([sys.executable, os.path.abspath(__file__), os.path.join(STORE, "latest"), "--refresh"] + ([] if trial() else ["--latest"]), cwd=ROOT, env=clean, stdin=subprocess.DEVNULL, stdout=log, stderr=log, start_new_session=True)


def alive(pid):
    try:
        os.kill(pid, 0)
        return True
    except PermissionError:
        return True
    except OSError:
        return False


def named(folders):
    want = {os.path.realpath(x) for x in folders}
    for path in (os.path.join(ROOT, "Build", "FIRST"), os.path.join(ROOT, "Build", "Queue", "named")):
        try:
            with open(path, "r+") as f:
                fcntl.flock(f, fcntl.LOCK_EX)
                rows = f.read().splitlines()
                for i, row in enumerate(rows):
                    row = row.strip().rstrip("/")
                    if row and (os.path.realpath(os.path.join(ROOT, row)) in want or "/" not in row and row in {os.path.basename(x) for x in want}):
                        f.seek(0)
                        f.truncate()
                        f.write("".join(r + "\n" for r in rows[:i] + rows[i + 1:]))
                        return True
        except OSError:
            pass
    return False


def integrating():
    pid = os.getppid()
    while pid > 1:
        row = subprocess.run(["ps", "-o", "ppid=,command=", "-p", str(pid)], capture_output=True, text=True).stdout.split(None, 1)
        if len(row) < 2:
            return False
        if re.match(r"(?:\S*/)?zsh (?:-\S+ )*(?:\S*/)?Tools/integrate\.sh(?:\s|$)", row[1]):
            return True
        pid = int(row[0])
    return False


def urgent(words):
    tools = [w for w in words if "/" in w and "=" not in w and os.path.isfile(w) and os.access(w, os.X_OK)]
    return integrating() or named([os.path.dirname(os.path.abspath(w)) for w in tools])


def newer(a):
    out = []
    for name, text in sorted((getattr(a, "given", None) or {}).items()):
        try:
            if os.stat(a.places[name]).st_mtime > began:
                with open(a.places[name], "rb") as f:
                    if f.read() != text.data:
                        out.append(name)
        except OSError:
            pass
    return out


def called(path):
    name = os.path.basename(path)[:-6]
    twins = {n[:-6].lower(): n[:-6] for n in os.listdir(os.path.join(ROOT, "Sources")) if n.endswith(".swift")}
    return name if twins.get(name.lower(), name) == name else name + "Test"


def names_of(a):
    out = [(called(path), path) for path in a.files]
    if a.main:
        name = called(a.main)
        out.append((name if read(a.main, name, True, a.define).library else "main", a.main))
    return out


def renew(a):
    moved = []
    for name, text in (getattr(a, "given", None) or {}).items():
        for turn in range(10):
            try:
                young = time.time() - os.stat(a.places[name]).st_mtime < 1.5
                new = read(a.places[name], name, True, a.define)
            except OSError:
                a.gone.add(name)
                break
            if new.data == text.data:
                a.gone.discard(name)
                break
            if not young:
                a.asked.setdefault(name, five(text.data))
                a.given[name] = new
                a.gone.discard(name)
                moved.append(name)
                break
            time.sleep(0.5)
        else:
            moved.append(name)
    return moved


def prove(build, hits, a):
    wrong, marks = [], {}
    given = getattr(a, "given", None) or {}
    for name, text in build.texts.items():
        data = text.data
        if name in given:
            if given[name].data != data:
                wrong.append(f"{name} is not the file you named")
            if name not in a.gone:
                try:
                    with open(a.places[name], "rb") as f:
                        data = f.read()
                except OSError:
                    a.gone.add(name)
        marks[name] = five(data)
        if hits is None:
            if data != text.data:
                wrong.append(f"{name} was compiled as {five(text.data)[:8]}, the file is {marks[name][:8]}")
            continue
        slot = os.path.dirname(hits[name]) if name in hits else ""
        if os.path.basename(slot) != (Text(name, data, text.own, build.work.defines) if name in given else text).key:
            wrong.append(f"{name} was compiled as {five(text.data)[:8]}, the file is {marks[name][:8]}" if data != text.data else f"{name} comes from another text")
            continue
        seen = [n[2:] for n in os.listdir(slot) if n.startswith("m.") and n.count(".") == 1]
        if seen and seen != [marks[name]]:
            wrong.append(f"{name} was compiled as {seen[0][:8]}, the file is {marks[name][:8]}")
    wrong += [f"{name} is missing" for name in given if name not in build.texts]
    return marks, wrong


def yours(a, marks):
    given = getattr(a, "given", None) or {}
    extra = lambda n: f" (changed after you asked, was {a.asked[n][:8]})" if n in a.asked and a.asked[n] != marks[n] else " (the file is gone since)" if n in a.gone else ""
    return ". Your files in it: " + ", ".join(f"{n} {marks[n][:8]}{extra(n)}" for n in sorted(given)) if given else ""


def book(build, a, target):
    given = getattr(a, "given", None) or {}
    put(target.removesuffix(".new") + ".files", "".join(f"{mark}  {name}.swift{'  ' + os.path.abspath(a.places[name]) if name in given else ''}\n" for name, mark in sorted(a.marks.items())).encode())


def swapped(build):
    old = sorted(n for n, r in build.replaced.items() if r.startswith("using") and n in build.texts)
    out = sorted(n for n, r in build.replaced.items() if r.startswith("leaving out"))
    return (". NOT THE FILE ASKED FOR, an older one: " + ", ".join(f"{n} {five(build.texts[n].data)[:8]}" for n in old) if old else "") + (". LEFT OUT: " + " ".join(out) if out else "")


def strange(build, a, marks):
    out, home, where = [], os.path.join(ROOT, "Sources"), "Sources now"
    if trial() and a.list is None and not a.latest:
        home, where = trial(), "trial " + trial_name()
    for name in sorted(build.texts):
        if name == "PartCatalog" or name in (getattr(a, "given", None) or {}):
            continue
        try:
            with open(os.path.join(home, name + ".swift"), "rb") as f:
                if five(f.read()) != marks[name]:
                    out.append(f"{name} {marks[name][:8]}")
        except OSError:
            out.append(f"{name} {marks[name][:8]} (not in {where.removesuffix(' now')})")
    if out:
        print(f"not as in {where}: " + ", ".join(out))


class Gate:
    places = {"door": ["door1", "door2"], "small": ["door1", "door2"], "checks": ["checkdoor1", "checkdoor2"], "shared": ["door1", "door2"]}

    def __init__(self, a, first):
        self.rank = 0 if first else 1
        self.arrived, self.held, self.name, self.since = began, None, None, 0
        self.a, self.folder, self.told, self.place = a, os.path.abspath(a.folder), False, None
        if a.check or a.refresh or a.ship:
            return
        self.place = os.path.join(STORE, "place", sha(os.path.realpath(self.folder), a.name)[:32])
        try:
            with open(self.place) as f:
                then, pid = f.read().split()
            if time.time() - os.stat(self.place).st_mtime < 900 and float(then) < began and not alive(int(pid)):
                self.arrived = float(then)
                print(f"this build keeps the place of the one you stopped, which asked {(began - self.arrived) / 60:.0f} min ago", flush=True)
        except (OSError, ValueError):
            pass

    def pulse(self):
        if self.place:
            put(self.place, f"{self.arrived:.6f} {os.getpid()}".encode())
        if self.a.check or self.a.refresh or self.a.ship:
            return False
        if not self.told and newer(self.a):
            self.told = True
            print("changed while this build waits: " + " ".join(newer(self.a)) + ". Your files are read again when its turn comes. To compare two versions, give each its own folder", flush=True)
        if self.rank and named([self.folder]):
            self.rank, os.environ["VESPER_FIRST"] = 0, "1"
            print("the coordinator let this build go first", flush=True)
            return True
        return False

    def enter(self, name):
        global waited
        if self.held:
            self.held.close()
        start = time.time()
        self.held = Line(name).wait(f"{self.rank}.{self.arrived:017.6f}.{os.getpid()}", lambda: [(n, 0) for n in self.places[name]], 1, lambda n: f"waiting at the door, {n} ahead", self.pulse)
        if self.place:
            try:
                os.unlink(self.place)
            except OSError:
                pass
        self.name, self.since = name, time.time()
        SEATS.early = {"small": 60, "shared": 90}.get(name, 0)
        waited += time.time() - start

    def held_for(self):
        return self.name or "-", f"{time.time() - self.since if self.held else 0:.1f}"


def guess(build):
    work, base, lent = build.work, read_green(), []
    for name, text in work.texts.items():
        if work.interface(text) is None:
            old = work.interface(Text(name, base[name], False, work.defines)) if name in base else None
            work.gives[text.key] = old or {}
            lent.append(text.key)
    count = len(build.survey()[2])
    for key in lent:
        del work.gives[key]
    return count


def gather(a):
    texts, given, parts = {}, {}, None
    a.held = []
    if not hasattr(a, "places"):
        a.places = {}
    if a.source:
        if not hasattr(a, "before"):
            a.before = min([os.stat(os.path.join(a.source, n)).st_mtime for n in os.listdir(a.source) if n.endswith(".swift")] or [0])
        for path in sorted(os.listdir(a.source)):
            if path.endswith(".swift"):
                texts[path[:-6]] = read(os.path.join(a.source, path), path[:-6], not a.ship and path != "PartCatalog.swift", a.define)
        guard(a, texts)
        return list(texts.values()), {n: files for n, files in app_parts().items() if all(f in texts for f in files)}
    mine = getattr(a, "given", None)
    for path in a.files if mine is None else []:
        if not path.endswith(".swift"):
            sys.exit(f"{path}: only .swift files")
        name = called(path)
        text = read(path, name, True, a.define)
        if name in given and given[name].data != text.data:
            sys.exit(f"NOT BUILT: you named two different files called {name}.swift: {a.places[name]} and {path}")
        given[name] = text
        a.places[name] = path
    if a.main and mine is None:
        name = called(a.main)
        text = read(a.main, name, True, a.define)
        if not text.library:
            name, text = "main", read(a.main, "main", True, a.define)
        if name in given and given[name].data != text.data:
            sys.exit(f"NOT BUILT: you named two different files for {name}: {a.places[name]} and {a.main}")
        given[name] = text
        a.places[name] = a.main
    given = a.given = given if mine is None else mine
    if a.list is not None:
        wanted = [n for n in re.split(r"[,\s]+", a.list) if n]
        missing = [n for n in wanted if n not in given and not os.path.exists(os.path.join(ROOT, "Sources", n + ".swift"))]
        if missing:
            sys.exit("no such source: " + " ".join(missing))
    elif a.everything:
        wanted = [n[:-6] for n in os.listdir(trial() or os.path.join(ROOT, "Sources")) if n.endswith(".swift")]
    else:
        wanted = app_list()
        have = lambda n: n in given or os.path.exists(os.path.join(ROOT, "Sources", n + ".swift"))
        parts = {n: files for n, files in app_parts().items() if all(have(f) for f in files)}
        wanted += [f for files in parts.values() for f in files]
    if any(t.library for t in given.values()):
        wanted = [n for n in wanted if n != "main"]
    held = set()
    try:
        with open(os.path.join(ROOT, "Build", "Held.txt")) as f:
            held = {line.split()[0] for line in f if line.split()}
    except OSError:
        pass
    for name in dict.fromkeys(wanted):
        path, back = os.path.join(a.everything and trial() or os.path.join(ROOT, "Sources"), name + ".swift"), False
        if name in held and a.list is None and not a.everything and os.path.exists(os.path.join(ROOT, "Build", "Good", name + ".swift")):
            path, back = os.path.join(ROOT, "Build", "Good", name + ".swift"), True
        if name not in given and os.path.exists(path):
            start = time.time()
            texts[name] = read(path, name, False, a.define)
            if back:
                a.held.append(name)
            else:
                texts[name].born = start
    texts.update(given)
    a.base = stamp()
    a.held = [n for n in a.held if a.latest]
    green = {} if a.latest or a.everything or a.list is not None else read_green()
    if green:
        library = any(t.library for t in given.values())
        kept = trial()
        a.newer = sorted(n for n, d in green.items() if n not in given and n != "PartCatalog" and fresher(n, d, kept)) if kept else sorted(n for n, t in texts.items() if not t.own and n != "PartCatalog" and n not in held and green.get(n) != t.data)
        texts = {n: Text(n, d, False, a.define) for n, d in green.items() if n != "main" or not library}
        for t in texts.values() if a.refresh and kept else []:
            t.born = time.time()
        texts.update(given)
        parts = {n: files for n, files in app_parts().items() if all(f in texts for f in files)}
    guard(a, texts)
    if parts is not None and "PartCatalog" not in given and "ScenePart" in texts:
        texts["PartCatalog"] = Text("PartCatalog", catalog(parts), False, a.define)
        a.catalog = True
    return list(texts.values()), parts


def lane():
    if os.environ.get("VESPER_FREE") or os.environ.get("VESPER_LANE"):
        return
    os.environ["VESPER_BEGAN"] = str(began)
    line = [os.path.join(ROOT, "Tools", "compile.sh"), sys.executable, os.path.abspath(__file__)] + sys.argv[1:]
    sys.stdout.flush()
    os.execv(line[0], line)


def whole(build, tool, a, target):
    texts = build.texts
    key = sha(tool.id, "whole", *[t.key for _, t in sorted(texts.items())], *a.define, any(t.library for t in texts.values()))
    kept = os.path.join(STORE, "whole", key)
    if not os.path.exists(kept):
        lane()
        while quiet():
            time.sleep(1)
        build.work.sources()
        line = ["xcrun", "swiftc", "-swift-version", "5", "-O", "-wmo", "-num-threads", os.environ.get("VESPER_THREADS", "4"), "-module-name", MODULE, "-target", TARGET]
        for d in a.define:
            line += ["-D", d]
        if any(t.library for t in texts.values()):
            line.append("-parse-as-library")
        done = Running.run(line + [f"src/{n}.swift" for n in sorted(texts)] + ["-o", "out"], build.work.dir)
        if done.returncode:
            print("\n".join(sorted({x for x in done.stderr.splitlines() if "error:" in x})[:40]) or done.stderr[-2000:])
            return done.returncode
        for name, text in texts.items():
            with open(os.path.join(build.work.dir, "src", name + ".swift"), "rb") as f:
                if f.read() != text.data:
                    print(f"NOT BUILT: the compiler was given another {name} than the one asked for; run the build again")
                    return 1
        os.makedirs(os.path.dirname(kept), exist_ok=True)
        os.replace(os.path.join(build.work.dir, "out"), kept)
    os.utime(kept)
    if os.environ.get("VESPER_PARENT"):
        try:
            os.kill(int(os.environ["VESPER_PARENT"]), 0)
        except OSError:
            return 143
    moved = renew(a)
    if moved:
        print("changed while the program was compiled: " + " ".join(sorted(moved)) + ". Building again with the newer", flush=True)
        return 75
    a.marks, wrong = prove(build, None, a)
    if wrong:
        print("NOT BUILT: " + "; ".join(wrong))
        return 1
    subprocess.run(["cp", "-c", kept, target + ".new"], check=True)
    book(build, a, target)
    os.replace(target + ".new", target)
    return 0


def link(build, tool, hits, target):
    folder = build.work.dir
    os.makedirs(folder, exist_ok=True)
    objects = []
    for name in sorted(hits):
        path = hits[name]
        here = os.path.join(folder, name + ".o")
        if os.path.exists(here):
            os.unlink(here)
        os.link(path + ".o", here)
        for used in (path, path + ".o"):
            os.utime(used)
        objects.append(name + ".o")
    done = Running.run([tool.link[0]] + objects + tool.link[1:] + ["-o", "out"], folder)
    if done.returncode:
        print(done.stderr[-4000:])
        return done.returncode
    shutil.move(os.path.join(folder, "out"), target + ".new")
    os.replace(target + ".new", target)
    return 0


def remember(build, a):
    texts = build.texts
    for name, text in texts.items():
        if text.own or text.born is None or name in ("main", "PartCatalog"):
            continue
        path = os.path.join(STORE, "good", name + ".swift")
        try:
            if os.stat(path).st_mtime >= text.born:
                continue
        except OSError:
            pass
        put(path, text.data)
        os.utime(path, (text.born, text.born))
    def shared(text):
        if not text.own:
            return True
        try:
            with open(os.path.join(ROOT, "Sources", text.name + ".swift"), "rb") as f:
                return f.read() == text.data
        except OSError:
            return False
    if trial():
        if a.refresh and "main" in texts and not build.replaced:
            put(os.path.join(STORE, "fresh"), b"")
            put(os.path.join(STORE, "home"), trial().encode())
        return
    base = read_green()
    if "main" not in texts:
        return
    if a.ship and a.spare != [a.source]:
        print(f"the shared set stays as it was, because this build comes from {a.spare[-1]}, not from Sources")
        return
    lost = rows(base) - rows({n: t.data for n, t in texts.items()})
    if app_parts():
        lost &= app_parts().keys()
    if lost and (a.ship or a.latest or build.left):
        if a.ship or a.latest:
            print("the shared set stays as it was, because this build lacks parts it has: " + " ".join(sorted(lost)))
        return
    if a.ship and os.path.exists(os.path.join(STORE, "base")) and os.stat(os.path.join(STORE, "base")).st_mtime > a.before:
        return
    if a.ship or a.catalog and "main" in texts and not a.define and stamp() == a.base and all(shared(t) for t in texts.values()):
        new = {n: t.data for n, t in texts.items()}
        if new != base:
            put(os.path.join(STORE, "base"), marshal.dumps(new))
        if a.ship or a.latest:
            put(os.path.join(STORE, "fresh"), b"")


def aside(a, target):
    if not a.check and not a.refresh and not a.keep and not a.ship and os.path.exists(target):
        os.replace(target, target + ".old")
        if os.path.exists(target + ".files"):
            os.replace(target + ".files", target + ".old.files")
        print(f"the earlier {os.path.basename(target)} is now {os.path.basename(target)}.old")


def behind(build, a):
    out = []
    for name in sorted((set(a.newer) | set(a.held) | set(build.texts) | {f for files in build.left.values() for f in files}) - {"PartCatalog"}):
        text, path = build.texts.get(name), os.path.join(ROOT, "Sources", name + ".swift")
        if text is not None and text.own and os.path.realpath(a.places.get(name, "")) != os.path.realpath(path):
            continue
        try:
            if trial() and a.list is None and not a.latest and not (text and fresher(name, text.data, trial())):
                continue
            with open(path, "rb") as f:
                if text is None or f.read() != text.data:
                    out.append(name)
        except OSError:
            pass
    return out


def tell(build, a, good=True, passed=()):
    others = f"other files: from trial {trial_name()}" if trial() else f"other files: the last set that compiled, {old() / 60:.0f} min old"
    if a.newer and passed:
        print(f"{others}. Name a file to use yours, or add --latest")
    elif a.newer:
        print(f"{others}. Newer in Sources: " + " ".join(a.newer[:12]) + (f" and {len(a.newer) - 12} more" if len(a.newer) > 12 else "") + ". Name a file to use yours, or add --latest")
    if a.held:
        print("held back by the coordinator (Build/Held.txt): " + " ".join(sorted(a.held)) + ". Name the file to use the one in Sources")
    if a.catalog and good:
        have = rows({n: t.data for n, t in build.texts.items()})
        print("parts: " + " ".join(sorted(have)))
        missing = sorted((set(app_parts()) | rows(read_green())) - have)
        if missing:
            print("PARTS NOT IN THIS BUILD: " + " ".join(missing) + " (not in the set used, or left out; name their files or add --latest)")
    for reason in sorted(set(build.replaced.values())):
        print(f"{reason}: " + " ".join(sorted(n + (f" {five(build.texts[n].data)[:8]}" if n in build.texts else "") for n, r in build.replaced.items() if r == reason)))


def main():
    p = argparse.ArgumentParser(prog="Tools/app.sh")
    p.add_argument("folder")
    p.add_argument("files", nargs="*")
    p.add_argument("--main")
    p.add_argument("--with", dest="list")
    p.add_argument("--name", default="vesper")
    p.add_argument("--quick", action="store_true")
    p.add_argument("--whole", action="store_true")
    p.add_argument("--good", action="store_true", help=argparse.SUPPRESS)
    p.add_argument("--latest", action="store_true")
    p.add_argument("--refresh", action="store_true", help=argparse.SUPPRESS)
    p.add_argument("--strict", action="store_true")
    p.add_argument("--from", dest="source", help=argparse.SUPPRESS)
    p.add_argument("--keep", help=argparse.SUPPRESS)
    p.add_argument("--ship", action="store_true", help=argparse.SUPPRESS)
    p.add_argument("--check", action="store_true")
    p.add_argument("--everything", action="store_true", help=argparse.SUPPRESS)
    p.add_argument("-D", dest="define", action="append", default=[])
    a = p.parse_intermixed_args()
    a.newer, a.catalog, a.asked, a.gone = [], False, {}, set()
    shared = os.path.realpath(os.path.join(ROOT, "Sources"))
    a.spare = [f for f in (a.source, os.environ.get("FROM") if a.ship else None) if f and os.path.isdir(f) and os.path.realpath(f) != shared]
    if trial() and a.list is None and not a.latest:
        a.spare.append(trial())
    os.makedirs(STORE, exist_ok=True)
    helpers()
    folder = os.path.abspath(a.folder)
    if folder == os.path.join(ROOT, "Sources") or folder.startswith(os.path.join(ROOT, "Sources") + os.sep):
        sys.exit("never build into Sources")
    if a.source and (os.path.realpath(a.source) + os.sep).startswith(os.path.realpath(os.path.join(ROOT, "Sources")) + os.sep):
        sys.exit("--from needs a copy of the sources, never Sources itself")
    if a.refresh and not os.environ.get("VESPER_REFRESH"):
        held = open(os.path.join(STORE, "refreshed"), "a")
        try:
            fcntl.flock(held, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            return 0
        if min(old(), age("refreshed") if held.tell() else 1e9) < 300 and warm():
            return 0
        held.write(".")
        held.flush()
        os.set_inheritable(held.fileno(), True)
        os.environ["VESPER_REFRESH"] = "1"
        os.environ["VESPER_JOBS"] = "3"
    asked, heir = os.environ.pop("VESPER_FIRST", ""), os.environ.pop("VESPER_NAMED", "")
    first = a.ship or not a.check and not a.refresh and (heir == str(os.getppid()) or named([folder]))
    if asked and not first and not heir:
        print("VESPER_FIRST is only for the integration and for builds the coordinator names. This one goes by order of arrival", flush=True)
    if os.environ.get("VESPER_QUIET") and still():
        os.environ["VESPER_FREE"] = "1"
    if a.ship:
        os.environ.setdefault("VESPER_JOBS", "5")
    if first:
        os.environ["VESPER_FIRST"], os.environ["VESPER_NAMED"] = "1", str(os.getpid())
    if a.ship and a.whole:
        os.environ["VESPER_FREE"] = "1"
    gate = None
    if not a.whole:
        os.nice(0 if a.refresh else 5 if first else 10)
        if not os.environ.get("VESPER_FREE") and not os.environ.get("VESPER_LANE"):
            while quiet():
                time.sleep(1)
            gate = Gate(a, first)
            if a.check:
                gate.enter("checks")
    tool = Tool()
    a.define = sorted(set(a.define))
    if a.whole and not a.source:
        named_now = "\n".join(f"{n}={os.path.abspath(p)}" for n, p in names_of(a))
        for turn in range(3):
            kept = tempfile.mkdtemp(prefix="whole.", dir=STORE)
            try:
                first = [x for x in sys.argv[1:] if x != "--whole"]
                code = Running.run([sys.executable, os.path.abspath(__file__)] + first + ["--keep", kept], group=True, output=False).returncode
                if code == 0:
                    code = Running.run([sys.executable, os.path.abspath(__file__), folder, "--whole", "--from", kept, "--name", a.name] + [x for d in a.define for x in ("-D", d)], group=True, output=False, env=dict(os.environ, VESPER_PARENT=str(os.getpid()), VESPER_YOURS=named_now)).returncode
            finally:
                shutil.rmtree(kept, ignore_errors=True)
            if code != 75:
                break
        if code == 75:
            print("NOT BUILT: your files keep changing while the program is compiled. Leave them alone for a few minutes, or build from a copy")
            code = 1
        if code:
            aside(a, os.path.join(folder, a.name))
        return code
    if a.whole:
        os.makedirs(folder, exist_ok=True)

    def make(stats=None):
        made = Build(*gather(a), tool, not a.quick, a.define, "check" if a.check else "Onone" if a.quick else "O", not a.strict)
        made.ship, made.fresh, made.gate, made.spare = a.ship, a.refresh, gate, a.spare
        made.work.stats = stats or made.work.stats
        return made

    build = make()
    for row in os.environ.get("VESPER_YOURS", "").split("\n") if a.whole else []:
        name, _, path = row.partition("=")
        if name in build.texts:
            build.texts[name].own = True
            a.places[name] = path
            a.given = {**(getattr(a, "given", None) or {}), name: build.texts[name]}

    def enter(name):
        nonlocal build
        build.work.close()
        build.work.gives.clear()
        slim()
        gate.enter(name)
        again(renew(a), "while this build waited", build.work.stats)

    def again(moved, when, stats):
        nonlocal build
        if moved:
            print(f"changed {when}: " + " ".join(sorted(moved)) + ". Building with the newer", flush=True)
        build.work.close()
        a.newer, a.catalog = [], False
        build = make(stats)

    if gate and not gate.held and (first or a.refresh):
        enter("shared" if a.refresh else "small" if guess(build) <= SMALL else "door")
    started = float(os.environ.get("VESPER_BEGAN", began))
    try:
        tidy()
        if a.whole:
            code = whole(build, tool, a, os.path.join(folder, a.name))
            if code == 75:
                return code
            if code:
                aside(a, os.path.join(folder, a.name))
            print(f"whole program exit {code} after {time.time() - started:.1f} s, {began - started:.1f} s of it waiting for a lane{yours(a, a.marks) if code == 0 else ''}")
            return code
        try:
            for turn in range(6):
                try:
                    hits = build.settle()
                except Ready as e:
                    enter("small" if e.args[0] <= SMALL else "door")
                    hits = build.settle()
                for path in hits.values() if not a.check else []:
                    try:
                        os.utime(path)
                        os.utime(path + ".o")
                    except OSError:
                        break
                else:
                    while quiet():
                        time.sleep(1)
                    moved = renew(a)
                    if not moved:
                        break
                    again(moved, "while it was compiled", build.work.stats)
            else:
                raise Broken({"main": {("main", "0:0", "your files keep changing while the program is compiled. Leave them alone for a minute, or build from a copy")}})
        except Broken as e:
            show(e.args[0])
            if a.asked and gate and gate.place:
                put(gate.place, f"{gate.arrived:.6f} {os.getpid()}".encode())
                print("the version when you asked was another one: " + ", ".join(f"{n} {m[:8]}" for n, m in sorted(a.asked.items())) + ". Ask again within 15 minutes and you keep your place")
            tell(build, a, False)
            aside(a, os.path.join(folder, a.name))
            note("build", 1, build.kind, f"{time.time() - started:.1f}", f"{waited:.1f}", len(build.texts), build.work.stats["compiled"], folder, *(gate.held_for() if gate else ("-", 0)), f"{SEATS.stuck:.1f}", os.getpid())
            print(f"exit 1 after {time.time() - started:.1f} s")
            return 1
        code = 0
        a.marks, wrong = prove(build, hits, a)
        if wrong:
            aside(a, os.path.join(folder, a.name))
            print("NOT BUILT: " + "; ".join(wrong))
            return 1
        if not a.check:
            os.makedirs(folder, exist_ok=True)
            target = os.path.join(folder, a.name)
            if a.keep:
                for n, t in build.texts.items():
                    put(os.path.join(a.keep, n + ".swift"), t.data)
            if a.source and a.ship:
                for n in os.listdir(a.source):
                    if n.endswith(".swift") and n[:-6] not in build.texts:
                        os.unlink(os.path.join(a.source, n))
                for n, t in build.texts.items():
                    put(os.path.join(a.source, n + ".swift"), t.data)
            code = 0 if a.keep else link(build, tool, hits, target)
            if code == 0 and not a.keep:
                book(build, a, target)
                remember(build, a)
            elif code:
                aside(a, target)
        without = behind(build, a) if a.check and not a.everything else []
        tell(build, a, True, without)
        s = build.work.stats
        note("build", code, build.kind, f"{time.time() - started:.1f}", f"{waited:.1f}", len(build.texts), s["compiled"], folder, *(gate.held_for() if gate else ("-", 0)), f"{SEATS.stuck:.1f}", os.getpid())
        wait = f", {waited:.1f} s of it at the door" if waited > 0.5 else ""
        strange(build, a, a.marks)
        print(f"{'checked in' if without else f'exit {code} after'} {time.time() - started:.1f} s{wait}: {len(build.texts)} files, {s['checked']} checked, {s['compiled']} compiled{yours(a, a.marks)}{'' if a.check else swapped(build)}")
        note("yours", os.getpid(), folder, code, *[f"{n}={a.marks[n]}={a.places[n]}" for n in sorted(getattr(a, "given", None) or {})])
        if without:
            print("PASSED, BUT NOT WITH: " + " ".join(without))
        return code
    finally:
        build.work.close()
        if not a.refresh and not a.check and not a.source:
            refresh()


if __name__ == "__main__":
    for number in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
        signal.signal(number, Running.end)
    if sys.argv[1:2] == ["--urgent"]:
        sys.exit(0 if urgent(sys.argv[2:]) else 1)
    sys.exit(main())
