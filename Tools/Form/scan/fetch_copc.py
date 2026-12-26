import io
import json
import os
import sys
import urllib.request

import laspy
import numpy as np
from laspy.copc import Bounds, CopcReader

AGENT = {"User-Agent": "scan-fetch/1.0"}


class Remote(io.RawIOBase):
    def __init__(self, url):
        self.url, self.at, self.got = url, 0, 0

    def seekable(self):
        return True

    def readable(self):
        return True

    def tell(self):
        return self.at

    def seek(self, to, how=0):
        self.at = to if how == 0 else self.at + to
        return self.at

    def read(self, n=-1):
        if n <= 0:
            return b""
        for tries in range(4):
            try:
                ask = urllib.request.Request(self.url, headers={**AGENT, "Range": f"bytes={self.at}-{self.at + n - 1}"})
                data = urllib.request.urlopen(ask, timeout=120).read()
                break
            except OSError:
                if tries == 3:
                    raise
        self.at += len(data)
        self.got += len(data)
        return data

    def readinto(self, into):
        data = self.read(len(into))
        into[: len(data)] = data
        return len(data)


def pull(urls, x, y, half, out):
    parts, got = [], 0
    for url in urls:
        source = Remote(url)
        reader = CopcReader(source)
        p = reader.query(bounds=Bounds(mins=np.array([x - half, y - half]), maxs=np.array([x + half, y + half])))
        if len(p):
            names = set(p.point_format.dimension_names)
            parts.append(np.c_[np.asarray(p.x) - x, np.asarray(p.y) - y, np.asarray(p.z), np.asarray(p.classification), np.asarray(p.return_number), np.asarray(p.number_of_returns), np.asarray(p.scan_angle) if "scan_angle" in names else np.zeros(len(p))])
        got += source.got
    a = np.concatenate(parts)
    base = float(np.floor(np.percentile(a[:, 2], 1)))
    a[:, 2] -= base
    os.makedirs(out, exist_ok=True)
    np.save(out + "/points.npy", a.astype("<f4"))
    kinds, counts = np.unique(a[:, 3].astype(int), return_counts=True)
    note = dict(urls=urls, centre=[x, y, base], half=half, points=len(a), megabytes=round(got / 1e6, 1), classes={int(k): int(c) for k, c in zip(kinds, counts)}, height=[float(a[:, 2].min()), float(a[:, 2].max())])
    json.dump(note, open(out + "/note.json", "w"), indent=1)
    print(out, json.dumps({k: note[k] for k in ("points", "megabytes", "classes", "height")}), flush=True)


if __name__ == "__main__":
    pull(sys.argv[5:], float(sys.argv[2]), float(sys.argv[3]), float(sys.argv[4]), sys.argv[1])
