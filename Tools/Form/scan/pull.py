import json
import os
import struct
import sys
import time
import urllib.request
import zlib

AGENT = {"User-Agent": "scan-fetch/1.0"}


def grab(url, path, span=None):
    part = path + ".part"
    for tries in range(8):
        have = os.path.getsize(part) if os.path.exists(part) else 0
        first = (span[0] if span else 0) + have
        last = str(span[1]) if span else ""
        if span and first > span[1]:
            break
        head = dict(AGENT)
        if have or span:
            head["Range"] = f"bytes={first}-{last}"
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=head), timeout=90) as r, open(part, "ab" if have and r.status == 206 else "wb") as w:
                size = int(r.headers.get("Content-Length") or 0)
                got = 0
                while data := r.read(1 << 20):
                    w.write(data)
                    got += len(data)
            if size and got < size:
                continue
            break
        except urllib.error.HTTPError as e:
            if e.code == 416:
                break
            time.sleep(15)
        except OSError:
            time.sleep(5)
    else:
        raise SystemExit("could not fetch " + url)
    os.rename(part, path)


def unzip_first(path, out):
    with open(path, "rb") as f:
        h = f.read(30)
        assert h[:4] == b"PK\3\4"
        method = struct.unpack("<H", h[8:10])[0]
        name, extra = struct.unpack("<HH", h[26:30])
        title = f.read(name)
        f.read(extra)
        assert method == 8
        d = zlib.decompressobj(-15)
        with open(out, "wb") as w:
            while data := f.read(1 << 20):
                w.write(d.decompress(data))
                if d.eof:
                    break
    return title.decode("utf8", "replace")


if __name__ == "__main__":
    name, file, url = sys.argv[1:4]
    span = tuple(int(v) for v in sys.argv[4].split("-")) if len(sys.argv) > 4 else None
    os.makedirs("raw/" + name, exist_ok=True)
    path = f"raw/{name}/{file}"
    start = time.time()
    if not os.path.exists(path):
        if span:
            grab(url, path + ".zpart", span)
            print("holds", unzip_first(path + ".zpart", path))
            os.remove(path + ".zpart")
        else:
            grab(url, path)
    log = f"raw/{name}/source.json"
    note = json.load(open(log)) if os.path.exists(log) else []
    if not any(q["file"] == file for q in note):
        note.append(dict(file=file, url=url, span=span, bytes=os.path.getsize(path)))
        json.dump(note, open(log, "w"), indent=1)
    print(name, file, round(os.path.getsize(path) / 1e6, 1), "MB", round(time.time() - start), "s", flush=True)
