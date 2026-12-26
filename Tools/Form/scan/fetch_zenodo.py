import json
import os
import sys
import urllib.parse
import urllib.request

AGENT = {"User-Agent": "scan-fetch/1.0"}


def get(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=120)


def fetch(record, name, only=None, most=400e6):
    d = json.load(get(f"https://zenodo.org/api/records/{record}"))
    m = d["metadata"]
    out = "raw/" + name
    os.makedirs(out, exist_ok=True)
    note = dict(record=record, page=f"https://zenodo.org/records/{record}", title=m.get("title"), by=[c["name"] for c in m.get("creators", [])], licence=(m.get("license") or {}).get("id"), about=m.get("description", "")[:1500], files=[])
    for f in d["files"]:
        if only and only not in f["key"]:
            continue
        if f["size"] > most:
            print("too big", f["key"], f["size"])
            continue
        path = os.path.join(out, "file-" + os.path.basename(f["key"]).replace(" ", "_"))
        if not os.path.exists(path) or os.path.getsize(path) != f["size"]:
            with get(f"https://zenodo.org/api/records/{record}/files/{urllib.parse.quote(f['key'])}/content") as r, open(path, "wb") as w:
                while data := r.read(1 << 20):
                    w.write(data)
        note["files"].append(dict(name=path, size=os.path.getsize(path)))
    json.dump(note, open(out + "/note.json", "w"), indent=1)
    print(name, "|", note["title"], "|", note["by"], "|", note["licence"], "|", [(f["name"], f["size"]) for f in note["files"]], "|", note["about"][:300].replace("\n", " "), flush=True)


if __name__ == "__main__":
    fetch(sys.argv[1], sys.argv[2], sys.argv[3] if len(sys.argv) > 3 else None)
